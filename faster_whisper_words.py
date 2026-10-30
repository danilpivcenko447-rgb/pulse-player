#!/usr/bin/env python3
"""Пословное распознавание вокала через faster-whisper (word_timestamps=True) -> JSON / Enhanced LRC.

Оптимизировано для музыки, рэпа и вокала:
- Подавление зацикливаний и бесконечных повторов фоновых бит-сэмплов (remove_degeneration_and_beat_loops)
- repetition_penalty=1.2 и condition_on_previous_text=False для защиты от дегенерации декодера
- Интеллектуальная разбивка на поэтические строки песни для караоке (split_words_into_lines):
  * Учёт пунктуации (.!? и запятые/двоеточия/тире)
  * Распознавание заглавных букв начала фраз
  * Музыкальные паузы (>= 0.20-0.35 с)
  * Контроль длины строк (до ~40-48 символов, без огромных простыней)
  * Перенос служебных слов (артиклей, союзов, местоимений) для естественности чтения
  * Межстрочная дедупликация бит-сэмплов
- Поддержка сохранения Enhanced LRC (.lrc) и JSON со словами
"""

import argparse
import json
import os
import re
import sys
from pathlib import Path

DEFAULT_MODEL = "large-v3"


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Распознавание вокала с таймкодами (faster-whisper, word_timestamps=True) -> JSON / LRC."
    )
    parser.add_argument("audio", help="путь к аудиофайлу (wav, mp3, flac, m4a и т.д.)")
    parser.add_argument(
        "-l", "--language",
        help="код языка аудио (ru, en, de, ...). Если не указан, язык определяется моделью автоматически.",
    )
    parser.add_argument("-m", "--model", default=DEFAULT_MODEL,
                        help=f"модель (по умолчанию {DEFAULT_MODEL})")
    parser.add_argument("-o", "--output",
                        help="путь к JSON-файлу со словами (по умолчанию: рядом с аудио, расширение .json)")
    parser.add_argument("--lrc",
                        help="путь к .lrc файлу для сохранения караоке-текста (Enhanced LRC)")
    parser.add_argument("--prompt",
                        help="подсказка контекста (исполнитель, название песни или стиль)")
    parser.add_argument("--device", choices=["cuda", "cpu"],
                        help="устройство (по умолчанию: cuda, если доступна, иначе cpu)")
    parser.add_argument(
        "--compute-type",
        help="точность вычислений: float16 (по умолчанию на GPU), int8_float16 (меньше видеопамяти), "
             "int8 (по умолчанию на CPU)",
    )
    parser.add_argument(
        "--vad", action="store_true", default=False,
        help="включить VAD-фильтр (НЕ рекомендуется для песен, полезно только для чистой речи)",
    )
    return parser.parse_args()


def fail(message: str, code: int = 1) -> None:
    print(f"Ошибка: {message}", file=sys.stderr)
    sys.exit(code)


def prepare_cuda_dlls() -> None:
    """Windows: подключает DLL cuBLAS/cuDNN из pip-пакетов nvidia-cublas-cu12 и nvidia-cudnn-cu12."""
    if os.name != "nt":
        return
    import importlib.util

    for name in ("nvidia.cublas", "nvidia.cudnn"):
        try:
            spec = importlib.util.find_spec(name)
        except ImportError:
            continue
        if not spec or not spec.submodule_search_locations:
            continue
        for base in spec.submodule_search_locations:
            bin_dir = Path(base) / "bin"
            if bin_dir.is_dir():
                try:
                    os.add_dll_directory(str(bin_dir))
                except Exception:
                    pass
                os.environ["PATH"] = str(bin_dir) + os.pathsep + os.environ.get("PATH", "")


def format_lrc_time(seconds: float) -> str:
    """Форматирует секунды в формат LRC [mm:ss.xx]."""
    total_cs = max(0, int(round(seconds * 100)))
    m = total_cs // 6000
    rest = total_cs % 6000
    s = rest // 100
    cs = rest % 100
    return f"{m:02d}:{s:02d}.{cs:02d}"


def clean_word_text(text: str) -> str:
    """Очищает слово от знаков препинания и приводит к нижнему регистру для сравнения."""
    return re.sub(r"[^\w']", "", text).lower()


def remove_degeneration_and_beat_loops(words: list, max_allowed_repeats: int = 4, trigger_threshold: int = 6) -> list:
    """
    Удаляет аппаратные зависания Whisper и зацикливания фоновых бит-сэмплов (когда сэмпл
    повторяется много раз в интро/бите).

    1. Отсекает артефакты с нулевой длительностью (<= 0.01 с) и зависания токенов на одной точке.
    2. Если паттерн из n слов (n от 1 до 6) повторяется trigger_threshold (>= 6) раз подряд,
       оставляет max_allowed_repeats (4) повтора, а все последующие десятки фоновых повторов отбрасывает.
       Обычные поэтические повторы в песнях (2-4 раза) сохраняются ПОЛНОСТЬЮ.
    """
    if not words:
        return []

    # Шаг 1: фильтрация мусорных токенов нулевой длины и зависаний на одном таймкоде
    valid_words = []
    for w in words:
        dur = w["end"] - w["start"]
        text_clean = clean_word_text(w["word"])
        if not text_clean:
            continue
        # Отсекаем нулевые артефакты
        if dur <= 0.01 and valid_words and abs(w["start"] - valid_words[-1]["end"]) < 0.02:
            continue

        if valid_words:
            prev = valid_words[-1]
            # Зависание на том же таймкоде с тем же словом
            if text_clean == clean_word_text(prev["word"]) and abs(w["start"] - prev["start"]) < 0.05:
                continue

        valid_words.append(w)

    # Шаг 2: скользящее окно для сжатия runaway-повторов бит-лупов (n от 6 до 1)
    current_words = valid_words
    for n in range(6, 0, -1):
        if len(current_words) < n * trigger_threshold:
            continue
        res = []
        i = 0
        while i < len(current_words):
            if i + n > len(current_words):
                res.extend(current_words[i:])
                break

            gram = tuple(clean_word_text(w["word"]) for w in current_words[i:i + n])
            if any(not g for g in gram):
                res.append(current_words[i])
                i += 1
                continue

            # Считаем непрерывные повторы n-граммы
            repeats = 1
            j = i + n
            while j + n <= len(current_words):
                nxt_gram = tuple(clean_word_text(w["word"]) for w in current_words[j:j + n])
                if nxt_gram == gram:
                    repeats += 1
                    j += n
                else:
                    break

            if repeats >= trigger_threshold:
                # Фоновый бит-луп или зацикливание декодера: сохраняем первые max_allowed_repeats
                res.extend(current_words[i:i + n * max_allowed_repeats])
                i = j  # отбрасываем все последующие дубликаты
            else:
                res.append(current_words[i])
                i += 1

        current_words = res

    return current_words


# Служебные слова, на которых грамматически нежелательно обрывать стихотворную строку
# (артикли, предлоги, союзы, притяжательные местоимения, связки).
# ПРИМЕЧАНИЕ: объектные местоимения (me, us, him, it) намеренно НЕ входят сюда, так как
# фразы вроде "let it flow by me" или "feel it" естественно заканчиваются на них.
UNSAFE_END = {
    'a', 'an', 'the', 'to', 'of', 'in', 'on', 'at', 'for', 'with', 'from', 'into', 'onto',
    'my', 'your', 'his', 'her', 'our', 'their', 'its',
    'i', "i'm", "i've", "i'll", "i'd", "you're", "we're", "they're", "it's",
    'he', 'she', 'we', 'they',
    'and', 'or', 'but', 'nor', 'so', 'as', 'than',
    'is', 'are', 'was', 'were', 'am',
    # Русские предлоги, союзы и притяжательные формы:
    'в', 'во', 'на', 'с', 'со', 'к', 'ко', 'у', 'о', 'об', 'по', 'из', 'за', 'от', 'до',
    'для', 'под', 'над', 'при', 'без', 'через', 'сквозь',
    'и', 'а', 'но', 'да', 'или', 'что', 'как', 'если', 'когда',
    'мой', 'твой', 'наш', 'ваш', 'их',
    'не', 'ни'
}

NON_STANDALONE_UPPER = {"I", "I'm", "I've", "I'll", "I'd"}


def split_segment_into_lines(words: list, max_chars: int = 68, max_words: int = 14) -> list:
    """
    Разбивает один сегмент Whisper на поэтические строки песни.
    Сегменты Whisper соответствуют законченным музыкальным/смысловым фразам песни.
    Разбиение сегмента на 2 строки происходит только если:
    1) Внутри сегмента есть точка/восклицание/вопрос (. ! ?) с началом новой фразы.
    2) Внутри сегмента есть выраженная музыкальная пауза (>= 0.50 с).
    3) Сегмент очень длинный (> 68 символов или > 14 слов).
    Гарантируется, что ни в одной половине не останется огрызка менее 3 слов (минимальное тело фразы).
    """
    if not words:
        return []

    total_len = sum(len(w["word"].strip()) for w in words) + len(words) - 1
    has_sentence_end = any(w["word"].strip()[-1] in ".!?" for w in words[:-1] if w["word"].strip())
    has_long_inner_pause = False
    for i in range(len(words) - 1):
        if words[i + 1]["start"] - words[i]["end"] >= 0.50:
            has_long_inner_pause = True
            break

    # Если сегмент укладывается в комфортную длину строки и не имеет внутренних точек/длинных пауз,
    # сохраняем его как единую цельную строку песни.
    if total_len <= max_chars and len(words) <= max_words and not has_sentence_end and not has_long_inner_pause:
        return [words]

    lines = []
    cur_line = []
    cur_len = 0

    for idx, w in enumerate(words):
        word_text = w["word"].strip()
        if not word_text:
            continue

        remaining_words = len(words) - idx

        if cur_line:
            prev_w = cur_line[-1]
            prev_text = prev_w["word"].strip()
            pause = max(0.0, w["start"] - prev_w["end"])

            has_strong_punct = bool(prev_text and prev_text[-1] in ".!?…")
            has_weak_punct = bool(prev_text and prev_text[-1] in ",;:—-")

            # Защита от огрызков: и в текущей строке, и в остатке должно быть не менее 3 слов
            can_split = len(cur_line) >= 3 and remaining_words >= 3

            split_strong = has_strong_punct and can_split
            split_pause = pause >= 0.50 and can_split
            split_weak = has_weak_punct and cur_len >= 30 and pause >= 0.18 and can_split
            split_len = (cur_len + len(word_text) + 1 >= max_chars or len(cur_line) >= max_words) and can_split

            if split_strong or split_pause or split_weak or split_len:
                carry = []
                while len(cur_line) >= 2 and clean_word_text(cur_line[-1]["word"]) in UNSAFE_END:
                    carry.insert(0, cur_line.pop())
                if cur_line:
                    lines.append(cur_line)
                    cur_line = carry
                    cur_len = sum(len(x["word"]) for x in cur_line) + max(0, len(cur_line) - 1)
                else:
                    cur_line = carry

        cur_line.append(w)
        cur_len += len(word_text) + 1

    if cur_line:
        lines.append(cur_line)
    return lines


def filter_repetitive_loop_fragments(lines_of_words: list, max_nearby: int = 4) -> list:
    """
    Удаляет случайные обрывки, одиночные слова и неполные подстроки,
    возникающие при зацикливании фонового бит-сэмпла или галлюцинациях Whisper.
    """
    result = []
    for i, line in enumerate(lines_of_words):
        line_clean = [clean_word_text(w["word"]) for w in line if clean_word_text(w["word"])]
        if not line_clean:
            continue
        line_set = set(line_clean)
        line_str = " ".join(line_clean)

        is_fragment = False
        start_idx = max(0, i - max_nearby)
        end_idx = min(len(lines_of_words), i + max_nearby + 1)
        for j in range(start_idx, end_idx):
            if i == j:
                continue
            other_clean = [clean_word_text(w["word"]) for w in lines_of_words[j] if clean_word_text(w["word"])]
            other_set = set(other_clean)
            other_str = " ".join(other_clean)

            # Если текущая строка заметно короче и является подстрокой или подмножеством слов более полной соседней строки:
            if len(other_clean) > len(line_clean) and (line_str in other_str or (len(line_clean) <= 2 and line_set.issubset(other_set))):
                is_fragment = True
                break

        if not is_fragment:
            result.append(line)
    return result


def split_words_into_lines(words: list) -> list:
    """
    Интеллектуальная разбивка потока слов песни на поэтические строки для караоке.
    СТРОГО уважает границы сегментов Whisper: сегменты никогда не склеиваются и не рвутся
    случайным образом, обеспечивая правильное начало и конец каждой строки песни.
    """
    if not words:
        return []

    # 1. Группируем слова строго по естественным сегментам Whisper
    segments = []
    current_seg_idx = None
    current_seg_words = []

    for w in words:
        seg_idx = w.get("segment", 0)
        if current_seg_idx is not None and seg_idx != current_seg_idx:
            if current_seg_words:
                segments.append(current_seg_words)
            current_seg_words = []
        current_seg_idx = seg_idx
        current_seg_words.append(w)

    if current_seg_words:
        segments.append(current_seg_words)

    # 2. Каждый сегмент превращаем в 1 или более гармоничных поэтических строк
    all_lines = []
    for seg_words in segments:
        seg_lines = split_segment_into_lines(seg_words)
        all_lines.extend(seg_lines)

    # 3. Фильтрация огрызков и фрагментов случайных слов (бит-лупов)
    clean_lines = filter_repetitive_loop_fragments(all_lines)

    # 4. Дедупликация строк: защита от зацикливания бит-лупа одинаковыми строками (> 3 раз подряд).
    # Повторы припева и рифм (2-3 раза подряд) сохраняются ПОЛНОСТЬЮ!
    final_lines = []
    consecutive_dup_count = 0
    prev_line_text = ""
    for line in clean_lines:
        line_text = " ".join(clean_word_text(x["word"]) for x in line).strip()
        if not line_text:
            continue
        if line_text == prev_line_text:
            consecutive_dup_count += 1
            if consecutive_dup_count >= 3:
                continue
        else:
            consecutive_dup_count = 0
            prev_line_text = line_text

        final_lines.append(line)

    return final_lines


def build_enhanced_lrc(lines_of_words: list) -> str:
    """Собирает список строк в формат Enhanced LRC с пословными таймкодами <mm:ss.xx>."""
    out_lines = []
    for line_words in lines_of_words:
        if not line_words:
            continue
        first_time = format_lrc_time(line_words[0]["start"])
        word_tags = []
        for w in line_words:
            w_text = w["word"].strip()
            if w_text:
                word_tags.append(f"<{format_lrc_time(w['start'])}>{w_text}")
        if word_tags:
            out_lines.append(f"[{first_time}] " + " ".join(word_tags))
    return "\n".join(out_lines) + "\n"


def transcribe_words(model_name: str, audio: str, language: str, device: str,
                     compute_type: str, vad: bool = False, prompt: str = None):
    """
    Выполняет транскрибацию через faster-whisper с подавлением артефактов и красивой разбивкой.
    """
    from faster_whisper import WhisperModel

    model = WhisperModel(model_name, device=device, compute_type=compute_type)

    transcribe_kwargs = {
        "language": language,
        "word_timestamps": True,
        # condition_on_previous_text=False предотвращает зацикливание декодера и утечку текста в инструментал
        "condition_on_previous_text": False,
        # repetition_penalty=1.15: штраф за повторение токенов, защищающий от галлюцинаций
        "repetition_penalty": 1.15,
        # vad_filter по умолчанию False для музыки (Silero VAD срезает вокал под битом)
        "vad_filter": vad,
        # no_speech_threshold=0.6: отсекает тишину и инструментальные участки от генерации случайных слов
        "no_speech_threshold": 0.6,
        # log_prob_threshold=-1.0: отсекает случайные догадки модели на инструментале
        "log_prob_threshold": -1.0,
        # compression_ratio_threshold=2.4: стандартная защита от дегенерации декодера
        "compression_ratio_threshold": 2.4,
        # Жадное детерминированное декодирование для максимальной точности
        "temperature": 0.0,
        # Встроенное отсечение бесконечных повторов на инструментальных участках
        "hallucination_silence_threshold": 2.0,
    }

    if prompt and prompt.strip():
        transcribe_kwargs["initial_prompt"] = prompt.strip()

    segments, info = model.transcribe(audio, **transcribe_kwargs)

    raw_words = []
    for seg_idx, segment in enumerate(segments):
        # Отсекаем сегменты, где вероятность отсутствия речи слишком высока
        if getattr(segment, "no_speech_prob", 0.0) is not None and segment.no_speech_prob > 0.65:
            continue
        for item in segment.words or []:
            text = str(item.word).strip()
            if not text or item.start is None or item.end is None:
                continue
            # Отсекаем низковероятностные шумы и галлюцинации токенов (< 0.20)
            prob = getattr(item, "probability", 1.0)
            if prob is not None and prob < 0.20:
                continue
            word_obj = {
                "word": text,
                "start": round(float(item.start), 3),
                "end": round(float(item.end), 3),
                "probability": round(float(prob), 3) if prob is not None else 1.0,
                "segment": seg_idx,
            }
            raw_words.append(word_obj)

    # 1. Подавление зацикливаний Whisper и циклических бит-сэмплов
    before_count = len(raw_words)
    flat_words = remove_degeneration_and_beat_loops(raw_words)
    removed = before_count - len(flat_words)
    if removed:
        print(f"[фильтр повторов] удалено слов-повторов бит-сэмплов: {removed}", file=sys.stderr)

    # 2. Интеллектуальная разбивка на поэтические строки песни
    lines_of_words = split_words_into_lines(flat_words)

    return flat_words, lines_of_words, info.language


def is_oom(exc: Exception) -> bool:
    return "out of memory" in str(exc).lower()


def is_cuda_libs_problem(exc: Exception) -> bool:
    text = str(exc).lower()
    return any(key in text for key in ("cudnn", "cublas", "could not load", "dll not found"))


def main() -> None:
    args = parse_args()

    audio_path = Path(args.audio)
    if not audio_path.is_file():
        fail(f"файл не найден: {audio_path}", 2)

    prepare_cuda_dlls()

    try:
        import ctranslate2
        import faster_whisper  # noqa: F401
    except ImportError as exc:
        fail(f"не установлена библиотека ({exc.name}). Выполните: pip install -U faster-whisper", 3)

    language = args.language.strip().lower() if args.language else None

    cuda_available = ctranslate2.get_cuda_device_count() > 0
    device = args.device or ("cuda" if cuda_available else "cpu")
    if device == "cuda" and not cuda_available:
        fail("видеокарта NVIDIA с CUDA не найдена для CTranslate2. Запустите с --device cpu "
             "или проверьте драйвер.", 3)

    compute_type = args.compute_type or ("float16" if device == "cuda" else "int8")

    print(f"Модель {args.model}, устройство {device}, точность {compute_type}...", file=sys.stderr)

    prompt = args.prompt
    if not prompt:
        prompt = audio_path.stem.replace("_", " ")

    try:
        try:
            flat_words, lines_of_words, detected = transcribe_words(
                args.model, str(audio_path), language, device, compute_type,
                vad=args.vad, prompt=prompt
            )
        except RuntimeError as exc:
            if device == "cuda" and compute_type == "float16" and is_oom(exc):
                print("Не хватило видеопамяти, повтор в режиме int8_float16...", file=sys.stderr)
                flat_words, lines_of_words, detected = transcribe_words(
                    args.model, str(audio_path), language, device, "int8_float16",
                    vad=args.vad, prompt=prompt
                )
            else:
                raise
    except ValueError as exc:
        fail(f"{exc} (проверьте код языка, например ru, en, de)", 2)
    except RuntimeError as exc:
        if is_oom(exc):
            fail("не хватило видеопамяти. Попробуйте --compute-type int8_float16, "
                 "--model medium или --device cpu.", 4)
        if device == "cuda" and is_cuda_libs_problem(exc):
            fail(f"{exc}\nНе найдены библиотеки CUDA 12 / cuDNN 9. Выполните: "
                 "pip install nvidia-cublas-cu12 nvidia-cudnn-cu12 "
                 "(или запустите с --device cpu).", 5)
        fail(str(exc), 5)

    if not flat_words:
        print("Предупреждение: слова не найдены.", file=sys.stderr)

    # Сохраняем JSON
    output_json_path = Path(args.output) if args.output else audio_path.with_suffix(".json")
    with open(output_json_path, "w", encoding="utf-8") as f:
        json.dump(flat_words, f, ensure_ascii=False, indent=2)

    # Сохраняем Enhanced LRC
    output_lrc_path = Path(args.lrc) if args.lrc else audio_path.with_suffix(".lrc")
    lrc_text = build_enhanced_lrc(lines_of_words)
    with open(output_lrc_path, "w", encoding="utf-8") as f:
        f.write(lrc_text)

    print(f"Язык: {detected}; слов: {len(flat_words)}; строк: {len(lines_of_words)}; LRC: {output_lrc_path.name}", file=sys.stderr)


if __name__ == "__main__":
    main()
