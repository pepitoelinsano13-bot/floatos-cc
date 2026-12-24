#!/usr/bin/env python3
"""
FloatTube Local Media Bridge for FloatOS (CC: Tweaked).
Serves YouTube search, video-to-Teletext 2x3 mosaic frames (pure 7-bit ASCII),
and raw DFPWM1a 48kHz audio chunks over HTTP on 127.0.0.1:8765.
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import threading
import time
from pathlib import Path

import numpy as np
from flask import Flask, Response, jsonify, request

CACHE_DIR = Path("/tmp/floattube_cache")
CACHE_DIR.mkdir(parents=True, exist_ok=True)

CHUNK_BYTES = 6000  # 48000 samples/sec * 1 bit/sample / 8 = 6000 bytes/sec
HEX_CHARS = "0123456789abcdef"

# Default FloatOS Midnight 16-color palette (RGB) matching floatos/lib/theme.lua
PALETTES = {
    "midnight": [
        (0xEC, 0xF2, 0xFF), (0xF5, 0x9E, 0x0B), (0xC0, 0x84, 0xFC), (0x38, 0xBD, 0xF8),
        (0xFA, 0xCC, 0x15), (0x4A, 0xDE, 0x80), (0xF4, 0x72, 0xB6), (0x1E, 0x29, 0x3B),
        (0x64, 0x74, 0x8B), (0x22, 0xD3, 0xEE), (0x81, 0x8C, 0xF8), (0x13, 0x20, 0x3A),
        (0x0B, 0x12, 0x20), (0x16, 0xA3, 0x4A), (0xF4, 0x3F, 0x5E), (0x07, 0x0B, 0x14),
    ],
    "default": [
        (0xF0, 0xF0, 0xF0), (0xF2, 0xB2, 0x33), (0xE5, 0x7F, 0xD8), (0x99, 0xB2, 0xF2),
        (0xDE, 0xDE, 0x6C), (0x7F, 0xCC, 0x19), (0xF2, 0xB2, 0xCC), (0x4C, 0x4C, 0x4C),
        (0x99, 0x99, 0x99), (0x4C, 0x99, 0xB2), (0xB2, 0x66, 0xE5), (0x33, 0x66, 0xCC),
        (0x7F, 0x66, 0x4C), (0x57, 0xA6, 0x4E), (0xCC, 0x4C, 0x4C), (0x11, 0x11, 0x11),
    ],
}

# Precomputed Teletext 2x3 weights (bit 0..5 -> CC char 128+mask when bit5==0)
WEIGHTS = np.array([1, 2, 4, 8, 16, 32], dtype=np.int32)


def find_bin(name):
    p = shutil.which(name)
    if p:
        return p
    local = Path.home() / ".local" / "bin" / name
    if local.exists():
        return str(local)
    return None


FFMPEG_BIN = find_bin("ffmpeg")
YTDLP_BIN = find_bin("yt-dlp")

app = Flask(__name__)
JOBS = {}
JOBS_LOCK = threading.Lock()


def ascii_clean(text, max_len=120):
    s = str(text or "")
    s = s.encode("ascii", errors="ignore").decode("ascii")
    s = re.sub(r"[\r\n\t]+", " ", s).strip()
    return s[:max_len]


def format_duration(sec):
    try:
        s = max(0, int(sec))
    except Exception:
        return "?:??"
    m, r = divmod(s, 60)
    h, m = divmod(m, 60)
    if h > 0:
        return f"{h}:{m:02d}:{r:02d}"
    return f"{m}:{r:02d}"


def encode_rgb_frame_to_teletext(rgb_arr, w, h, palette_np):
    """
    rgb_arr: uint8 array of shape (h*3, w*2, 3)
    Returns {"t": [w-len ascii strings], "f": [hex], "b": [hex]}
    Char encoding: chr(64 + mask) where mask in 0..31 -> Lua maps to string.char(128 + mask)
    """
    # Reshape into cells: (h, w, 6, 3)
    cells = rgb_arr.reshape(h, 3, w, 2, 3).transpose(0, 2, 1, 3, 4).reshape(h, w, 6, 3).astype(np.float32)

    # Quantize to 2-color block using principal axis (mean + brightest/darkest extremes)
    flat_lum = cells[:, :, :, 0] * 0.299 + cells[:, :, :, 1] * 0.587 + cells[:, :, :, 2] * 0.114
    idx_min = np.argmin(flat_lum, axis=2)  # (h, w)
    idx_max = np.argmax(flat_lum, axis=2)  # (h, w)

    hy, wx = np.ogrid[:h, :w]
    c0 = cells[hy, wx, idx_min]  # (h, w, 3) darker anchor
    c1 = cells[hy, wx, idx_max]  # (h, w, 3) brighter anchor

    # Map both anchors to nearest palette color
    d0 = np.sum((c0[:, :, None, :] - palette_np[None, None, :, :]) ** 2, axis=3)
    d1 = np.sum((c1[:, :, None, :] - palette_np[None, None, :, :]) ** 2, axis=3)
    bg_idx = np.argmin(d0, axis=2)  # (h, w)
    fg_idx = np.argmin(d1, axis=2)  # (h, w)

    bg_rgb = palette_np[bg_idx]  # (h, w, 3)
    fg_rgb = palette_np[fg_idx]  # (h, w, 3)

    # Assign each of the 6 subpixels to fg (1) or bg (0)
    dist_bg = np.sum((cells - bg_rgb[:, :, None, :]) ** 2, axis=3)  # (h, w, 6)
    dist_fg = np.sum((cells - fg_rgb[:, :, None, :]) ** 2, axis=3)  # (h, w, 6)
    bits = (dist_fg < dist_bg).astype(np.int32)  # (h, w, 6)

    # In CC:Tweaked teletext (128..159), bit 5 (bottom-right) MUST be 0; if 1, invert colors & mask!
    invert = bits[:, :, 5] == 1
    if np.any(invert):
        bits[invert] = 1 - bits[invert]
        tmp = bg_idx[invert].copy()
        bg_idx[invert] = fg_idx[invert]
        fg_idx[invert] = tmp

    masks = np.sum(bits[:, :, :5] * WEIGHTS[:5][None, None, :], axis=2)  # 0..31

    t_rows = []
    f_rows = []
    b_rows = []
    for y in range(h):
        t_rows.append("".join(chr(64 + int(m)) for m in masks[y]))
        f_rows.append("".join(HEX_CHARS[int(v)] for v in fg_idx[y]))
        b_rows.append("".join(HEX_CHARS[int(v)] for v in bg_idx[y]))
    return {"t": t_rows, "f": f_rows, "b": b_rows}


def encode_media_file(job, media_path, w, h, fps, theme_name):
    job["status"] = "encoding"
    job["progress"] = 45
    pal = np.array(PALETTES.get(theme_name, PALETTES["midnight"]), dtype=np.float32)

    dfpwm_path = CACHE_DIR / f"{job['jobId']}.dfpwm"
    frames_path = CACHE_DIR / f"{job['jobId']}.frames.json"

    # 1. Transcode audio to raw DFPWM1a 48kHz mono
    cmd_audio = [
        FFMPEG_BIN, "-y", "-i", str(media_path),
        "-vn", "-ac", "1", "-ar", "48000",
        "-c:a", "dfpwm", "-f", "dfpwm",
        str(dfpwm_path),
    ]
    proc_a = subprocess.run(cmd_audio, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, timeout=180)
    if proc_a.returncode != 0 or not dfpwm_path.exists():
        raise RuntimeError("ffmpeg audio dfpwm failed: " + proc_a.stderr.decode("utf-8", "ignore")[-200:])
    job["progress"] = 68

    # 2. Extract scaled RGB24 video frames at (w*2, h*3)
    fw, fh = w * 2, h * 3
    frame_bytes = fw * fh * 3
    cmd_video = [
        FFMPEG_BIN, "-i", str(media_path),
        "-vf", f"fps={fps},scale={fw}:{fh}:flags=bilinear",
        "-pix_fmt", "rgb24", "-f", "rawvideo", "-",
    ]
    proc_v = subprocess.Popen(cmd_video, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    frames = []
    max_frames = fps * 600  # cap at 10 minutes per video for RAM safety
    try:
        while len(frames) < max_frames:
            raw = proc_v.stdout.read(frame_bytes)
            if not raw or len(raw) < frame_bytes:
                break
            arr = np.frombuffer(raw, dtype=np.uint8).reshape((fh, fw, 3))
            frames.append(encode_rgb_frame_to_teletext(arr, w, h, pal))
    finally:
        proc_v.stdout.close()
        proc_v.wait(timeout=30)

    if not frames:
        raise RuntimeError("No video frames extracted")

    audio_bytes = dfpwm_path.read_bytes()
    audio_chunks = (len(audio_bytes) + CHUNK_BYTES - 1) // CHUNK_BYTES

    frames_path.write_text(json.dumps(frames, separators=(",", ":")))

    job["frames"] = frames
    job["audioData"] = audio_bytes
    job["totalFrames"] = len(frames)
    job["audioChunks"] = audio_chunks
    job["chunkBytes"] = CHUNK_BYTES
    job["progress"] = 100
    job["status"] = "ready"


def run_prepare_job(job, url, w, h, fps, theme_name, local_media=None):
    try:
        media_path = local_media
        if media_path is None:
            if not YTDLP_BIN:
                raise RuntimeError("yt-dlp not found")
            job["status"] = "downloading"
            job["progress"] = 12
            out_tmpl = str(CACHE_DIR / f"{job['jobId']}.%(ext)s")
            # Fetch title first (best effort)
            info_proc = subprocess.run(
                [YTDLP_BIN, "--no-playlist", "--print", "%(title)s", url],
                capture_output=True, text=True, timeout=30,
            )
            if info_proc.returncode == 0 and info_proc.stdout.strip():
                job["title"] = ascii_clean(info_proc.stdout.strip().splitlines()[0], 80)

            cmd_dl = [
                YTDLP_BIN, "--no-playlist",
                "-f", "bv*[height<=360][ext=mp4]+ba[ext=m4a]/b[height<=360]/worst",
                "--merge-output-format", "mp4",
                "--max-filesize", "80M",
                "-o", out_tmpl,
                url,
            ]
            dl = subprocess.run(cmd_dl, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, timeout=240)
            if dl.returncode != 0:
                raise RuntimeError("yt-dlp failed: " + dl.stderr.decode("utf-8", "ignore")[-200:])

            matches = sorted(CACHE_DIR.glob(f"{job['jobId']}.*"))
            media_candidates = [p for p in matches if not p.name.endswith((".dfpwm", ".json", ".part"))]
            if not media_candidates:
                raise RuntimeError("Downloaded file missing")
            media_path = media_candidates[0]

        encode_media_file(job, media_path, w, h, fps, theme_name)
    except Exception as e:
        job["status"] = "error"
        job["error"] = ascii_clean(str(e), 200)


@app.route("/api/health")
def api_health():
    return jsonify({
        "ok": True,
        "version": "1.3.0",
        "ffmpeg": FFMPEG_BIN is not None,
        "ytdlp": YTDLP_BIN is not None,
    })


@app.route("/api/search")
def api_search():
    q = (request.args.get("q") or "").strip()
    limit = min(12, max(1, int(request.args.get("limit") or 8)))
    if not q:
        return jsonify({"results": []})
    if not YTDLP_BIN:
        return jsonify({"error": "yt-dlp missing", "results": []}), 500
    cmd = [
        YTDLP_BIN, "--flat-playlist", "--dump-single-json",
        "--no-warnings", f"ytsearch{limit}:{q}",
    ]
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
        if proc.returncode != 0:
            return jsonify({"error": ascii_clean(proc.stderr[-180:]), "results": []}), 502
        data = json.loads(proc.stdout)
        results = []
        for entry in data.get("entries") or []:
            vid = entry.get("id")
            if not vid:
                continue
            results.append({
                "id": vid,
                "title": ascii_clean(entry.get("title") or vid, 70),
                "channel": ascii_clean(entry.get("channel") or entry.get("uploader") or "", 30),
                "duration": format_duration(entry.get("duration")),
                "url": f"https://www.youtube.com/watch?v={vid}",
            })
        return jsonify({"results": results})
    except Exception as e:
        return jsonify({"error": ascii_clean(str(e), 180), "results": []}), 500


@app.route("/api/prepare")
def api_prepare():
    url = (request.args.get("url") or "").strip()
    if not url:
        return jsonify({"error": "missing url"}), 400
    w = max(16, min(100, int(request.args.get("w") or 52)))
    h = max(8, min(40, int(request.args.get("h") or 18)))
    fps = max(2, min(12, int(request.args.get("fps") or 8)))
    theme_name = (request.args.get("theme") or "midnight").lower()
    if theme_name not in PALETTES:
        theme_name = "midnight"

    key_str = f"{url}|{w}|{h}|{fps}|{theme_name}"
    job_id = hashlib.sha1(key_str.encode("utf-8")).hexdigest()[:12]

    with JOBS_LOCK:
        existing = JOBS.get(job_id)
        if existing and existing["status"] in ("downloading", "encoding", "ready"):
            return jsonify({
                "jobId": job_id,
                "status": existing["status"],
                "progress": existing["progress"],
                "title": existing["title"],
                "fps": existing["fps"],
                "w": existing["w"],
                "h": existing["h"],
                "totalFrames": existing.get("totalFrames", 0),
                "audioChunks": existing.get("audioChunks", 0),
                "chunkBytes": CHUNK_BYTES,
            })

        # Check disk cache
        dfpwm_path = CACHE_DIR / f"{job_id}.dfpwm"
        frames_path = CACHE_DIR / f"{job_id}.frames.json"
        if dfpwm_path.exists() and frames_path.exists():
            frames = json.loads(frames_path.read_text())
            audio_data = dfpwm_path.read_bytes()
            job = {
                "jobId": job_id,
                "status": "ready",
                "progress": 100,
                "title": ascii_clean(url, 60),
                "fps": fps,
                "w": w,
                "h": h,
                "frames": frames,
                "audioData": audio_data,
                "totalFrames": len(frames),
                "audioChunks": (len(audio_data) + CHUNK_BYTES - 1) // CHUNK_BYTES,
                "chunkBytes": CHUNK_BYTES,
            }
            JOBS[job_id] = job
            return jsonify({k: v for k, v in job.items() if k not in ("frames", "audioData")})

        job = {
            "jobId": job_id,
            "status": "downloading",
            "progress": 5,
            "title": ascii_clean(url, 60),
            "fps": fps,
            "w": w,
            "h": h,
            "totalFrames": 0,
            "audioChunks": 0,
            "chunkBytes": CHUNK_BYTES,
            "error": None,
        }
        JOBS[job_id] = job

    t = threading.Thread(target=run_prepare_job, args=(job, url, w, h, fps, theme_name), daemon=True)
    t.start()
    return jsonify({k: v for k, v in job.items() if k not in ("frames", "audioData")})


@app.route("/api/status/<job_id>")
def api_status(job_id):
    with JOBS_LOCK:
        job = JOBS.get(job_id)
        if not job:
            return jsonify({"error": "not found"}), 404
        return jsonify({k: v for k, v in job.items() if k not in ("frames", "audioData")})


@app.route("/api/audio/<job_id>/<int:chunk_idx>")
def api_audio(job_id, chunk_idx):
    with JOBS_LOCK:
        job = JOBS.get(job_id)
        if not job or job["status"] != "ready":
            return Response(b"", status=404)
        audio = job["audioData"]
    start = chunk_idx * CHUNK_BYTES
    if start >= len(audio):
        return Response(b"", status=404)
    return Response(audio[start:start + CHUNK_BYTES], mimetype="application/octet-stream")


@app.route("/api/frames/<job_id>/<int:start_idx>")
def api_frames(job_id, start_idx):
    count = max(1, min(24, int(request.args.get("count") or 8)))
    with JOBS_LOCK:
        job = JOBS.get(job_id)
        if not job or job["status"] != "ready":
            return jsonify({"frames": [], "eof": True}), 404
        frames = job["frames"]
    batch = frames[start_idx:start_idx + count]
    return jsonify({
        "start": start_idx,
        "frames": batch,
        "eof": (start_idx + len(batch)) >= len(frames),
    })


def main():
    parser = argparse.ArgumentParser(description="FloatTube local media bridge for CC:Tweaked")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8765)
    args = parser.parse_args()
    print(f"FloatTube bridge listening on http://{args.host}:{args.port}")
    print(f"  ffmpeg: {FFMPEG_BIN}")
    print(f"  yt-dlp: {YTDLP_BIN}")
    app.run(host=args.host, port=args.port, threaded=True)


if __name__ == "__main__":
    main()
