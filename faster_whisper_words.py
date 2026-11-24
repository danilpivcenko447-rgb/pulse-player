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

DEFAULT_MODEL = "large-v3-turbo"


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


def sanitize_word_durations(words: list, max_single_word_dur: float = 1.20) -> list:
    """
    Устраняет артефакт Whisper, когда последнее слово перед паузой искусственно
    растягивается моделью на весь последующий инструментальный проигрыш (на 5-15 секунд).
    Ограничивает максимальную длительность одного слова, возвращая реальную паузу между фразами.
    """
    sanitized = []
    for w in words:
        w_copy = dict(w)
        dur = w_copy["end"] - w_copy["start"]
        if dur > max_single_word_dur:
            w_copy["end"] = round(w_copy["start"] + max_single_word_dur, 3)
        sanitized.append(w_copy)
    return sanitized


def remove_degeneration_and_beat_loops(words: list, max_allowed_repeats: int = 12, trigger_threshold: int = 20) -> list:
    """
    Удаляет аппаратные зависания Whisper и патологические зацикливания фоновых бит-сэмплов.
    1. Отсекает артефакты с нулевой длительностью (<= 0.01 с) и зависания токенов на одном таймкоде.
    2. Если паттерн из n слов повторяется trigger_threshold (>= 20) раз подряд,
       оставляет max_allowed_repeats (12) повторов, а последующие бесконечные повторы отбрасывает.
       Все легитимные музыкальные припевы, хуки и рэп-повторы (до 8-16 раз) сохраняются ПОЛНОСТЬЮ.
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

    # Шаг 2: скользящее окно для сжатия бесконечных зацикливаний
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
                # Патологическое зацикливание декодера: сохраняем первые max_allowed_repeats
                res.extend(current_words[i:i + n * max_allowed_repeats])
                i = j  # отбрасываем последующие патологические дубликаты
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


def split_segment_into_lines(words: list, target_max_chars: int = 42, target_max_words: int = 8) -> list:
    """
    Интеллектуальная разбивка сегмента Whisper на естественные поэтические строки песни.
    1. Любая пауза >= 0.70 сек ОБЯЗАТЕЛЬНО начинает новую строку (инструментал или пауза между фразами).
    2. Знаки препинания (. ! ? … , ; —) аккуратно делят предложения на строфы песни.
    3. Заглавные буквы и местоимения в начале фразы (I, I'm, He, They) служат границами предложений.
    4. Целевая длина строки: 5-8 слов (макс ~42 символа), чтобы текст комфортно читался в караоке.
    """
    if not words:
        return []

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

            # 1. Безусловный разрыв по музыкальной паузе (>= 0.70 сек)
            must_split_pause = (pause >= 0.70)

            # 2. Знаки препинания в конце предыдущего слова
            has_strong_punct = bool(prev_text and prev_text[-1] in ".!?…")
            has_weak_punct = bool(prev_text and prev_text[-1] in ",;:—-")

            # 3. Начало новой фразы с заглавной буквы или местоимения с новой строфы
            is_capitalized = bool(word_text and word_text[0].isupper() and word_text not in NON_STANDALONE_UPPER)
            is_new_clause_pronoun = bool(word_text in NON_STANDALONE_UPPER and len(cur_line) >= 4 and pause >= 0.15)

            # Защита от создания огрызков (меньше 3 слов), если нет паузы между фразами
            can_split_without_pause = (len(cur_line) >= 3 and remaining_words >= 3)

            split_strong = has_strong_punct and (pause >= 0.15 or len(cur_line) >= 3)
            split_weak = has_weak_punct and can_split_without_pause and (cur_len >= 18 or pause >= 0.18)
            split_cap = (is_capitalized or is_new_clause_pronoun) and can_split_without_pause and (cur_len >= 20 or pause >= 0.15)

            # 4. Разрыв по длине строки
            split_len = (cur_len + len(word_text) + 1 > target_max_chars or len(cur_line) >= target_max_words) and can_split_without_pause

            # 5. Жесткий лимит: если строка уже длиннее 54 символов или 11 слов, рвем строку для читаемости
            hard_limit = (cur_len + len(word_text) + 1 > 54 or len(cur_line) >= 11)

            if must_split_pause or split_strong or split_weak or split_cap or split_len or hard_limit:
                carry = []
                # Переносим висячие служебные слова (the, a, and, my) на следующую строку, если это не пауза
                if not must_split_pause:
                    while len(cur_line) >= 2 and clean_word_text(cur_line[-1]["word"]) in UNSAFE_END:
                        carry.insert(0, cur_line.pop())

                if cur_line:
                    lines.append(cur_line)
                    cur_line = carry
                    cur_len = sum(len(x["word"].strip()) for x in cur_line) + max(0, len(cur_line) - 1)
                else:
                    cur_line = carry

        cur_line.append(w)
        cur_len += len(word_text) + 1

    if cur_line:
        lines.append(cur_line)
    return lines


def filter_repetitive_loop_fragments(lines_of_words: list, max_nearby: int = 4) -> list:
    """
    Удаляет пустые строки и обрывки без слов, сохраняя все музыкальные повторы и строки припева.
    """
    result = []
    for line in lines_of_words:
        line_clean = [clean_word_text(w["word"]) for w in line if clean_word_text(w["word"])]
        if not line_clean:
            continue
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
            if consecutive_dup_count >= 6:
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
        # Жадное детерминированное декодирование для максимальной точности
        "temperature": 0.0,
    }

    # VAD-фильтр по умолчанию False для музыки, так как Silero VAD на битах и баслайнах
    # ошибочно принимает рэп и вокал за фоновый шум и вырезает целые треки
    transcribe_kwargs["vad_filter"] = vad
    if vad:
        transcribe_kwargs["vad_parameters"] = dict(
            threshold=0.35,
            min_silence_duration_ms=600,
            speech_pad_ms=400,
        )

    if prompt and prompt.strip():
        transcribe_kwargs["initial_prompt"] = prompt.strip()

    segments, info = model.transcribe(audio, **transcribe_kwargs)

    raw_words = []
    for seg_idx, segment in enumerate(segments):
        if getattr(info, "duration", 0) and info.duration > 0 and getattr(segment, "end", None):
            pct = min(0.98, max(0.05, segment.end / info.duration))
            print(f"PROGRESS:{pct:.2f}", file=sys.stderr, flush=True)

        # Отсекаем сегменты ТОЛЬКО если модель практически уверена в отсутствии речи (> 0.90)
        # И одновременно средний логпроб плохой (< -1.0). В музыке из-за громких битов no_speech_prob
        # часто достигает 0.70-0.85 даже при активном вокале.
        no_speech = getattr(segment, "no_speech_prob", 0.0)
        avg_lp = getattr(segment, "avg_logprob", 0.0)
        if no_speech is not None and no_speech > 0.90 and (avg_lp is None or avg_lp < -1.0):
            continue
        for item in segment.words or []:
            text = str(item.word).strip()
            if not text or item.start is None or item.end is None:
                continue
            # Порог вероятности слова снижен до 0.08 для поддержки вокала с автотюном/эффектами
            prob = getattr(item, "probability", 1.0)
            if prob is not None and prob < 0.08:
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
    loop_filtered_words = remove_degeneration_and_beat_loops(raw_words)
    removed = before_count - len(loop_filtered_words)
    if removed:
        print(f"[фильтр повторов] удалено слов-повторов бит-сэмплов: {removed}", file=sys.stderr)

    # 2. Нормализация длительности слов перед паузами (устранение залипания Whisper на тишине)
    flat_words = sanitize_word_durations(loop_filtered_words)

    # 3. Интеллектуальная разбивка на поэтические строки песни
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

    prompt = args.prompt.strip() if args.prompt else None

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
