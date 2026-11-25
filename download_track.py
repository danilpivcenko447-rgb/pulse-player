#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Фоновый модуль загрузки аудиодорожек для Pulse Music Player.
Находит и скачивает трек в максимальном качестве (M4A/AAC/WebM до 320 kbps),
проставляет метаданные и скачивает обложку.
"""

import sys
import os
import json
import argparse
import urllib.request
import re

if sys.platform == "win32":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")

def sanitize_filename(name):
    clean = name.replace('\xa0', ' ')
    clean = re.sub(r'[<>:"/\\|?*]', '_', clean)
    clean = clean.strip('. ')
    return clean if clean else "track"

def _has_alnum(text):
    return any(ch.isalnum() for ch in (text or ""))

def build_search_query(artist, title, album=None, count=5):
    clean_title = (title or "").strip()
    clean_artist = (artist or "").strip()
    clean_album = (album or "").strip()
    # Если название состоит только из спецсимволов (например "?") или очень короткое,
    # добавляем альбом, чтобы YouTube не подменял его самым популярным хитом артиста
    if (not _has_alnum(clean_title) or len(clean_title) <= 2) and clean_album:
        return f"ytsearch{count}:{clean_artist} {clean_album} {clean_title} audio"
    return f"ytsearch{count}:{clean_artist} - {clean_title} audio"

def pick_best_entry(entries, artist, title, album=None, target_duration=0):
    if not entries:
        return None
    title_l = (title or "").strip().lower()
    album_l = (album or "").strip().lower()
    is_symbol_title = not _has_alnum(title_l)
    bad_words = ("cover", "karaoke", "slowed", "reverb", "8d", "nightcore", "instrumental")

    best_entry = entries[0]
    best_score = -1e9
    for idx, entry in enumerate(entries):
        if not entry:
            continue
        v_title = (entry.get("title") or "").lower()
        v_album = (entry.get("album") or "").lower()
        v_dur = entry.get("duration") or 0
        score = 10.0 - idx * 1.5

        if target_duration > 0 and v_dur > 0:
            diff = abs(v_dur - target_duration)
            if diff <= 5:
                score += 40.0
            elif diff <= 15:
                score += 20.0
            else:
                score -= min(50.0, diff * 0.4)

        if is_symbol_title:
            if title_l and title_l in v_title:
                score += 35.0
            if album_l and (album_l in v_title or album_l in v_album):
                score += 20.0
        else:
            if title_l and title_l in v_title:
                score += 20.0
            if album_l and (album_l in v_title or album_l in v_album):
                score += 8.0

        for bw in bad_words:
            if bw in v_title and bw not in title_l:
                score -= 25.0

        if score > best_score:
            best_score = score
            best_entry = entry
    return best_entry

def download_track(artist, title, output_dir, cover_url=None, album=None, target_duration=0):
    import yt_dlp

    os.makedirs(output_dir, exist_ok=True)
    base_name = f"{sanitize_filename(artist)} - {sanitize_filename(title)}"
    out_template = os.path.join(output_dir, f"{base_name}.%(ext)s")

    # Если уже скачан файл в качественном контейнере с поддержкой тегов (.m4a или .mp3)
    for ext in ['.m4a', '.mp3']:
        cand = os.path.join(output_dir, f"{base_name}{ext}")
        if os.path.exists(cand) and os.path.getsize(cand) > 50000:
            cover_cand = os.path.join(output_dir, f"{base_name}_cover.jpg")
            cpath = os.path.abspath(cover_cand) if os.path.exists(cover_cand) else None
            res = {
                'filePath': os.path.abspath(cand),
                'artist': artist,
                'title': title,
                'album': album or "Spotify",
                'coverPath': cpath
            }
            print(f"RESULT:{json.dumps(res)}", flush=True)
            return True

    search_query = build_search_query(artist, title, album, count=5)
    print(f"STATUS:Поиск: {artist} - {title}...", flush=True)

    def ytdl_hook(d):
        if d['status'] == 'downloading':
            total = d.get('total_bytes') or d.get('total_bytes_estimate') or 0
            downloaded = d.get('downloaded_bytes', 0)
            if total > 0:
                p = downloaded / total
                print(f"PROGRESS:{p:.2f}", flush=True)
        elif d['status'] == 'finished':
            print("PROGRESS:1.00", flush=True)

    # Приоритет отдаётся контейнеру M4A (AAC) для 100% совместимости с Windows Explorer и нативными ID3/MP4-тегами
    ydl_opts = {
        'format': 'bestaudio[ext=m4a]/bestaudio[ext=mp3]/m4a/bestaudio/best',
        'noplaylist': True,
        'quiet': True,
        'no_warnings': True,
        'progress_hooks': [ytdl_hook],
        'outtmpl': out_template
    }

    try:
        search_opts = {'noplaylist': True, 'quiet': True, 'no_warnings': True, 'extract_flat': True}
        target_url = search_query
        with yt_dlp.YoutubeDL(search_opts) as s_ydl:
            s_info = s_ydl.extract_info(search_query, download=False)
            if s_info and 'entries' in s_info and s_info['entries']:
                best = pick_best_entry(s_info['entries'], artist, title, album, target_duration)
                if best and (best.get('url') or best.get('webpage_url')):
                    target_url = best.get('webpage_url') or best.get('url')

        with yt_dlp.YoutubeDL(ydl_opts) as ydl:
            info = ydl.extract_info(target_url, download=True)
            entry = info['entries'][0] if (info and 'entries' in info and info['entries']) else info
            if not entry:
                print("ERROR:Трек не найден в сети", file=sys.stderr, flush=True)
                return False

            filename = ydl.prepare_filename(entry)
            if not os.path.exists(filename):
                for ext in ['.m4a', '.mp3', '.webm', '.opus', '.ogg']:
                    cand = os.path.splitext(filename)[0] + ext
                    if os.path.exists(cand):
                        filename = cand
                        break

            if not os.path.exists(filename):
                print("ERROR:Файл не был сохранен на диск", file=sys.stderr, flush=True)
                return False

            cover_path = None
            if cover_url:
                try:
                    cover_cand = os.path.join(output_dir, f"{base_name}_cover.jpg")
                    req = urllib.request.Request(cover_url, headers={"User-Agent": "Mozilla/5.0"})
                    with urllib.request.urlopen(req, timeout=5) as resp, open(cover_cand, 'wb') as f:
                        f.write(resp.read())
                    if os.path.exists(cover_cand) and os.path.getsize(cover_cand) > 1000:
                        cover_path = cover_cand
                except Exception:
                    pass

            # Если успешно скачался .m4a или .mp3, удаляем старый .webm без тегов, чтобы не дублировать место
            if filename.lower().endswith(('.m4a', '.mp3')):
                for f in os.listdir(output_dir):
                    if f.lower().endswith(('.webm', '.opus')):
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
        print(f"ERROR:{str(e)}", file=sys.stderr, flush=True)
        return False

def get_stream_url(artist, title, album=None, target_duration=0):
    import time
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

    import yt_dlp
    search_query = build_search_query(artist, title, album, count=5)
    ydl_opts = {
        'format': 'bestaudio[ext=m4a]/bestaudio/best',
        'noplaylist': True,
        'quiet': True,
        'no_warnings': True,
        'skip_download': True,
        'simulate': True,
    }
    try:
        with yt_dlp.YoutubeDL(ydl_opts) as ydl:
            info = ydl.extract_info(search_query, download=False)
            if not info or 'entries' not in info or not info['entries']:
                print("ERROR:Трек не найден в сети", file=sys.stderr, flush=True)
                return False

            entry = pick_best_entry(info['entries'], artist, title, album, target_duration)
            if not entry:
                print("ERROR:Трек не найден в сети", file=sys.stderr, flush=True)
                return False
            stream_url = entry.get('url')
            duration = entry.get('duration') or 0
            if not stream_url:
                print("ERROR:Не удалось получить URL аудиопотока", file=sys.stderr, flush=True)
                return False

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
                # Ограничиваем размер кэша до 200 записей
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
        print(f"ERROR:{str(e)}", file=sys.stderr, flush=True)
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
