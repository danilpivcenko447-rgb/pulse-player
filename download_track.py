#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Обновлённый модуль загрузки и потокового поиска аудиодорожек для Pulse Music Player.
Приоритизирует официальные аудио-источники (- Topic / Official Audio), сверяет длительность,
отсекает ремиксы/концерты/караоке, поддерживает fallback на резервных кандидатов и скачивает
в максимальном доступном качестве (M4A/AAC или MP3) с обложкой.
"""

import sys
import os
import json
import time
import argparse
import subprocess
import urllib.request
import re

if sys.platform == "win32":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")

DEFAULT_HEADERS = {
    "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
}


def ensure_yt_dlp():
    try:
        import yt_dlp
        return yt_dlp
    except ImportError:
        try:
            print("STATUS:Автоустановка модуля yt-dlp...", flush=True)
            subprocess.run(
                [sys.executable, "-m", "pip", "install", "--user", "--quiet", "-U", "yt-dlp"],
                timeout=50,
                check=False,
            )
            import site
            import importlib
            user_site = site.getusersitepackages()
            if user_site and user_site not in sys.path:
                sys.path.insert(0, user_site)
            importlib.invalidate_caches()
            import yt_dlp
            return yt_dlp
        except Exception:
            return None


def sanitize_filename(name):
    clean = (name or "").replace('\xa0', ' ')
    clean = re.sub(r'[<>:"/\\|?*]', '_', clean)
    clean = clean.strip('. ')
    return clean if clean else "track"


def _has_alnum(text):
    return any(ch.isalnum() for ch in (text or ""))


def build_search_query(artist, title, album=None, count=8):
    clean_title = (title or "").strip()
    clean_artist = (artist or "").strip()
    clean_album = (album or "").strip()
    # Если название состоит только из спецсимволов или слишком короткое, добавляем альбом для точности
    if (not _has_alnum(clean_title) or len(clean_title) <= 2) and clean_album:
        return f"ytsearch{count}:{clean_artist} {clean_album} {clean_title} audio"
    return f"ytsearch{count}:{clean_artist} - {clean_title} audio"


def rank_entries(entries, artist, title, album=None, target_duration=0):
    """Ранжирует результаты поиска от наиболее точного студийного оригинала к менее релевантным."""
    if not entries:
        return []
    title_l = (title or "").strip().lower()
    artist_l = (artist or "").strip().lower()
    album_l = (album or "").strip().lower()
    is_symbol_title = not _has_alnum(title_l)

    bad_words = (
        "cover", "karaoke", "slowed", "reverb", "8d", "nightcore",
        "sped up", "instrumental", "live", "concert", "remix", "bass boosted"
    )
    good_channel_markers = ("- topic", "official", "vevo")

    scored = []
    for idx, entry in enumerate(entries):
        if not entry:
            continue
        v_title = (entry.get("title") or "").lower()
        v_album = (entry.get("album") or "").lower()
        v_channel = (entry.get("channel") or entry.get("uploader") or "").lower()
        v_dur = entry.get("duration") or 0
        v_desc = (entry.get("description") or "").lower()

        score = 12.0 - idx * 1.2

        # Жёстко штрафуем слишком короткие (<15с) или длинные (>20мин) ролики при обычной песне
        if target_duration > 0 and v_dur > 0:
            diff = abs(v_dur - target_duration)
            if diff <= 3:
                score += 48.0
            elif diff <= 8:
                score += 34.0
            elif diff <= 20:
                score += 15.0
            else:
                score -= min(60.0, diff * 0.45)

        if any(mk in v_channel for mk in good_channel_markers):
            score += 22.0
        if "provided to youtube" in v_desc or "official audio" in v_title:
            score += 18.0

        if artist_l and (artist_l in v_title or artist_l in v_channel):
            score += 12.0

        if is_symbol_title:
            if title_l and title_l in v_title:
                score += 35.0
            if album_l and (album_l in v_title or album_l in v_album):
                score += 20.0
        else:
            if title_l and title_l in v_title:
                score += 22.0
            if album_l and (album_l in v_title or album_l in v_album):
                score += 10.0

        for bw in bad_words:
            if bw in v_title and bw not in title_l and bw not in album_l:
                score -= 28.0

        scored.append((score, entry))

    scored.sort(key=lambda pair: pair[0], reverse=True)
    return [pair[1] for pair in scored]


def _download_cover(cover_url, cover_cand):
    if not cover_url:
        return None
    try:
        req = urllib.request.Request(cover_url, headers=DEFAULT_HEADERS)
        with urllib.request.urlopen(req, timeout=8) as resp, open(cover_cand, 'wb') as f:
            f.write(resp.read())
        if os.path.exists(cover_cand) and os.path.getsize(cover_cand) > 1000:
            return cover_cand
    except Exception:
        pass
    return None


def download_track(artist, title, output_dir, cover_url=None, album=None, target_duration=0):
    yt_dlp = ensure_yt_dlp()
    if yt_dlp is None:
        print("ERROR:Не установлен yt-dlp (установите Python pip install -U yt-dlp)", file=sys.stderr, flush=True)
        return False

    os.makedirs(output_dir, exist_ok=True)
    base_name = f"{sanitize_filename(artist)} - {sanitize_filename(title)}"
    out_template = os.path.join(output_dir, f"{base_name}.%(ext)s")

    # Проверяем уже скачанный файл в контейнерах M4A/MP3/Opus
    for ext in ['.m4a', '.mp3']:
        cand = os.path.join(output_dir, f"{base_name}{ext}")
        if os.path.exists(cand) and os.path.getsize(cand) > 50000:
            cover_cand = os.path.join(output_dir, f"{base_name}_cover.jpg")
            cpath = os.path.abspath(cover_cand) if os.path.exists(cover_cand) else _download_cover(cover_url, cover_cand)
            res = {
                'filePath': os.path.abspath(cand),
                'artist': artist,
                'title': title,
                'album': album or "Spotify",
                'coverPath': cpath
            }
            print(f"RESULT:{json.dumps(res)}", flush=True)
            return True

    search_query = build_search_query(artist, title, album, count=8)
    print(f"STATUS:Поиск лучшего источника: {artist} - {title}...", flush=True)

    def ytdl_hook(d):
        if d['status'] == 'downloading':
            total = d.get('total_bytes') or d.get('total_bytes_estimate') or 0
            downloaded = d.get('downloaded_bytes', 0)
            if total > 0:
                p = downloaded / total
                print(f"PROGRESS:{p:.2f}", flush=True)
        elif d['status'] == 'finished':
            print("PROGRESS:1.00", flush=True)

    ydl_opts = {
        'format': 'bestaudio[ext=m4a]/bestaudio[ext=mp3]/m4a/bestaudio/best',
        'noplaylist': True,
        'quiet': True,
        'no_warnings': True,
        'retries': 1,
        'fragment_retries': 1,
        'extractor_retries': 0,
        'concurrent_fragment_downloads': 4,
        'socket_timeout': 6,
        'source_address': '0.0.0.0',
        'extractor_args': {'youtube': {'player_client': ['android', 'web']}},
        'http_headers': DEFAULT_HEADERS,
        'progress_hooks': [ytdl_hook],
        'outtmpl': out_template
    }

    yt_query = build_search_query(artist, title, album, count=4)
    sc_query = f"scsearch2:{artist.strip()} - {title.strip()}"
    candidates = []
    for query in [yt_query, sc_query]:
        try:
            search_opts = {
                'noplaylist': True, 'quiet': True, 'no_warnings': True,
                'extract_flat': True, 'socket_timeout': 5, 'extractor_retries': 0,
                'source_address': '0.0.0.0'
            }
            with yt_dlp.YoutubeDL(search_opts) as s_ydl:
                s_info = s_ydl.extract_info(query, download=False)
                if s_info and 'entries' in s_info and s_info['entries']:
                    ranked = rank_entries(s_info['entries'], artist, title, album, target_duration)
                    for cand in ranked[:2]:
                        url = cand.get('webpage_url') or cand.get('url')
                        if url and url not in candidates:
                            candidates.append(url)
                    if candidates:
                        break
        except Exception:
            continue

    if not candidates:
        candidates = [search_query, sc_query]

    last_error = "Трек не найден в сети"
    for target_url in candidates:
        try:
            with yt_dlp.YoutubeDL(ydl_opts) as ydl:
                info = ydl.extract_info(target_url, download=True)
                entry = info['entries'][0] if (info and 'entries' in info and info['entries']) else info
                if not entry:
                    continue

                filename = ydl.prepare_filename(entry)
                if not os.path.exists(filename):
                    for ext in ['.m4a', '.mp3', '.webm', '.opus', '.ogg']:
                        cand = os.path.splitext(filename)[0] + ext
                        if os.path.exists(cand):
                            filename = cand
                            break

                if not os.path.exists(filename) or os.path.getsize(filename) < 10000:
                    continue

                cover_cand = os.path.join(output_dir, f"{base_name}_cover.jpg")
                cover_path = _download_cover(cover_url, cover_cand)

                # Удаляем старые временные/неподдерживаемые аудио-остатки
                if filename.lower().endswith(('.m4a', '.mp3')):
                    for f in os.listdir(output_dir):
                        if f.lower().endswith(('.webm', '.opus', '.part')):
                            f_clean = f.replace('\xa0', ' ')
                            if f_clean.startswith(base_name):
                                try:
                                    os.remove(os.path.join(output_dir, f))
                                except Exception:
                                    pass

                duration = entry.get('duration') or 0
                res = {
                    'filePath': os.path.abspath(filename),
                    'artist': artist,
                    'title': title,
                    'album': album or "Spotify",
                    'duration': duration,
                    'coverPath': cover_path
                }
                print(f"RESULT:{json.dumps(res)}", flush=True)
                return True
        except Exception as e:
            last_error = str(e)
            continue

    print(f"ERROR:{last_error}", file=sys.stderr, flush=True)
    return False


def get_stream_url(artist, title, album=None, target_duration=0):
    cache_path = os.path.join(os.path.expanduser("~"), ".pulse_stream_cache.json")
    cache_key = f"{artist.strip().lower()} - {title.strip().lower()} | {(album or '').strip().lower()}"
    cache = {}
    if os.path.exists(cache_path):
        try:
            with open(cache_path, 'r', encoding='utf-8') as cf:
                cache = json.load(cf)
            if cache_key in cache:
                item = cache[cache_key]
                # Ссылка на аудиопоток действительна 4 часа
                if time.time() - item.get('timestamp', 0) < 14400:
                    res = {
                        'streamUrl': item['streamUrl'],
                        'artist': artist,
                        'title': title,
                        'duration': item.get('duration', 0)
                    }
                    print(f"STREAM:{json.dumps(res)}", flush=True)
                    return True
        except Exception:
            cache = {}

    yt_dlp = ensure_yt_dlp()
    if yt_dlp is None:
        print("ERROR:Не установлен yt-dlp (pip install -U yt-dlp)", file=sys.stderr, flush=True)
        return False

    search_queries = [
        build_search_query(artist, title, album, count=4),
        f"scsearch2:{artist.strip()} - {title.strip()}",
    ]
    flat_opts = {
        'noplaylist': True,
        'quiet': True,
        'no_warnings': True,
        'extract_flat': True,
        'socket_timeout': 5,
        'extractor_retries': 0,
        'source_address': '0.0.0.0',
        'http_headers': DEFAULT_HEADERS,
    }
    resolve_opts = {
        'format': 'bestaudio[ext=m4a]/bestaudio[ext=mp3]/bestaudio/best',
        'noplaylist': True,
        'quiet': True,
        'no_warnings': True,
        'skip_download': True,
        'socket_timeout': 5,
        'extractor_retries': 0,
        'source_address': '0.0.0.0',
        'extractor_args': {'youtube': {'player_client': ['android', 'web']}},
        'http_headers': DEFAULT_HEADERS,
    }
    last_err = "Трек не найден в сети"
    for sq in search_queries:
        try:
            # Этап 1: Быстрый плоский поиск (~1.4 с вместо 55+ с полного разбора всех 6 результатов)
            with yt_dlp.YoutubeDL(flat_opts) as s_ydl:
                s_info = s_ydl.extract_info(sq, download=False)
                if not s_info or 'entries' not in s_info or not s_info['entries']:
                    continue

                ranked = rank_entries(s_info['entries'], artist, title, album, target_duration)
                cand_urls = []
                for cand in ranked[:2]:
                    if not cand:
                        continue
                    u = cand.get('webpage_url') or cand.get('url')
                    if u:
                        cand_urls.append((u, cand.get('duration') or 0))
                if not cand_urls:
                    continue

            # Этап 2: Извлекаем прямой аудиопоток ТОЛЬКО у лучшего кандидата (~1.7 с)
            stream_url = None
            duration = 0
            with yt_dlp.YoutubeDL(resolve_opts) as ydl:
                for target_url, est_dur in cand_urls:
                    try:
                        info = ydl.extract_info(target_url, download=False)
                        if info and info.get('url'):
                            stream_url = info.get('url')
                            duration = info.get('duration') or est_dur or 0
                            break
                    except Exception:
                        continue

            if not stream_url:
                continue

            res = {
                'streamUrl': stream_url,
                'artist': artist,
                'title': title,
                'duration': duration
            }

            try:
                cache[cache_key] = {
                    'streamUrl': stream_url,
                    'duration': duration,
                    'timestamp': time.time()
                }
                if len(cache) > 200:
                    oldest_keys = sorted(cache.keys(), key=lambda k: cache[k].get('timestamp', 0))[:50]
                    for ok in oldest_keys:
                        cache.pop(ok, None)
                with open(cache_path, 'w', encoding='utf-8') as cf:
                    json.dump(cache, cf, ensure_ascii=False)
            except Exception:
                pass

            print(f"STREAM:{json.dumps(res)}", flush=True)
            return True
        except Exception as e:
            last_err = str(e)
            continue

    print(f"ERROR:{last_err}", file=sys.stderr, flush=True)
    return False


def main():
    parser = argparse.ArgumentParser(description="Pulse Music Player Track Downloader")
    parser.add_argument("--artist", required=True, help="Исполнитель трека")
    parser.add_argument("--title", required=True, help="Название трека")
    parser.add_argument("--output-dir", default=None, help="Каталог для сохранения")
    parser.add_argument("--cover-url", default=None, help="URL обложки")
    parser.add_argument("--album", default=None, help="Название альбома или плейлиста")
    parser.add_argument("--duration", type=int, default=0, help="Ожидаемая длительность трека в секундах")
    parser.add_argument("--get-url", action="store_true", help="Только получить URL потока для онлайн-прослушивания без скачивания")

    args = parser.parse_args()
    if args.get_url:
        success = get_stream_url(args.artist, args.title, args.album, args.duration)
    else:
        out_dir = args.output_dir or os.path.join(os.path.expanduser("~"), "Music", "Pulse")
        success = download_track(args.artist, args.title, out_dir, args.cover_url, args.album, args.duration)
    sys.exit(0 if success else 1)


if __name__ == "__main__":
    main()
