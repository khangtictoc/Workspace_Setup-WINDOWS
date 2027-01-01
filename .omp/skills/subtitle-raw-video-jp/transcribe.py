"""Transcribe a video/audio file to SRT with faster-whisper.

Stack version 1.1.0 (see CHANGELOG.md). Runs from the tool home venv; models
live in <tool home>/models, CUDA libs in <tool home>/venv.

Pipeline:
- large-v3 + word_timestamps, NO VAD for the main pass:
  * Silero VAD false-positives on background music / moans and makes Whisper
    stretch segment timestamps across long regions while dropping dialogue.
  * large-v3 ships alignment heads so word_timestamps works (kotoba-whisper
    ct2 builds crash with an access violation on word_timestamps).
- 480 s chunks keep memory bounded (full-length no-VAD word alignment tried
  a 2.4 GiB allocation on a 136 min file).
- Cues are built from word timestamps: split at sentence punctuation, pauses
  (>= gap-split) or char budget; lead-in, hold, gap and min/max duration
  clamping; filters drop Whisper hallucinations and moan walls.
- Gap recovery (1.1.0): Silero VAD marks speech regions, portions not covered
  by any cue are re-transcribed locally with word timestamps, so dialogue that
  the long pass hallucinated/skipped (or that the filters dropped) is restored.
"""
import argparse
import os
import re
import sys
import time
from pathlib import Path

import numpy as np


def register_cuda_dlls() -> None:
    """Make pip-installed CUDA libs (cublas/cudnn) visible to CTranslate2."""
    home = Path(__file__).resolve().parent
    nvidia_dir = home / "venv" / "Lib" / "site-packages" / "nvidia"
    for dll_dir in nvidia_dir.glob("*/bin"):
        if dll_dir.is_dir():
            os.add_dll_directory(str(dll_dir))
            os.environ["PATH"] = f"{dll_dir}{os.pathsep}{os.environ.get('PATH', '')}"


if os.name == "nt":
    register_cuda_dlls()

from faster_whisper import WhisperModel  # noqa: E402  (after DLL registration)
from faster_whisper.audio import decode_audio  # noqa: E402
from faster_whisper.vad import VadOptions, get_speech_timestamps  # noqa: E402

DEFAULT_MODEL = str(
    Path(__file__).resolve().parent / "models" / "faster-whisper-large-v3"
)
SAMPLE_RATE = 16000
PUNCT_END = "。！？!?…"
SPACE_RE = re.compile(r"\s+")
BAD_TEXT_RE = re.compile(r"ご視聴|チャンネル|登録|次回予告|字幕")
MOAN_CHARS = set("あぁアァーんンっッはぁハァうぅウゥえぇエェおぉオォふぅフゥひゃヒャ")
PUNCT_RE = re.compile(r"[、。！？!?…\s　]")


def fmt_time(seconds: float) -> str:
    ms = int(round(seconds * 1000))
    hours, ms = divmod(ms, 3_600_000)
    minutes, ms = divmod(ms, 60_000)
    secs, ms = divmod(ms, 1000)
    return f"{hours:02d}:{minutes:02d}:{secs:02d},{ms:03d}"


def clean_token(text: str) -> str:
    return SPACE_RE.sub("", text).strip()


def core_of(text: str) -> str:
    return PUNCT_RE.sub("", text)


def is_hallucination(text: str) -> bool:
    return bool(BAD_TEXT_RE.search(text))


def is_moan_wall(text: str) -> bool:
    core = core_of(text)
    if not core:
        return True
    kana = sum(1 for ch in core if ch in MOAN_CHARS)
    return len(core) >= 5 and kana / len(core) > 0.9 and len(set(core)) <= 3


def is_long_repetitive(text: str, duration: float) -> bool:
    core = core_of(text)
    if not core:
        return True
    return duration > 8 and len(set(core)) <= 8 and (len(core) / len(set(core))) >= 2.5


def split_segment(words, max_chars: int, max_dur: float, gap_split: float):
    chunks = []
    cur = []
    cur_text = ""
    for w in words:
        token = clean_token(w["w"])
        if not token:
            continue
        gap = w["s"] - cur[-1]["e"] if cur else 0.0
        exceed_chars = bool(cur) and len(cur_text) + len(token) > max_chars
        exceed_dur = bool(cur) and (w["e"] - cur[0]["s"] > max_dur)
        pause = bool(cur) and gap >= gap_split
        boundary_punct = bool(cur) and bool(cur_text) and cur_text[-1] in PUNCT_END
        if cur and (exceed_chars or exceed_dur or pause or boundary_punct):
            chunks.append(cur)
            cur = []
            cur_text = ""
        cur.append({"w": token, "s": w["s"], "e": w["e"]})
        cur_text += token
        if token and token[-1] in PUNCT_END and len(cur_text) >= 6:
            chunks.append(cur)
            cur = []
            cur_text = ""
    if cur:
        chunks.append(cur)
    out = []
    for chunk in chunks:
        text = "".join(x["w"] for x in chunk).strip()
        if text:
            out.append({"s": chunk[0]["s"], "e": chunk[-1]["e"], "text": text})
    return out


def to_cues(raw_chunks, lead: float, hold: float):
    cues = []
    for c in raw_chunks:
        cues.append({"s": max(0.0, c["s"] - lead), "e": c["e"] + hold, "text": c["text"]})
    return cues


def clamp_cues(cues, gap: float, min_dur: float, max_dur: float):
    cues.sort(key=lambda c: (c["s"], c["e"]))
    for i in range(1, len(cues)):
        if cues[i]["s"] < cues[i - 1]["e"] + gap:
            cues[i]["s"] = cues[i - 1]["e"] + gap
    for c in cues:
        c["e"] = max(c["e"], c["s"] + min_dur)
        c["e"] = min(c["e"], c["s"] + max_dur)
    for i in range(len(cues) - 2, -1, -1):
        limit = cues[i + 1]["s"] - gap
        if cues[i]["e"] > limit:
            cues[i]["e"] = max(cues[i]["s"] + 0.5, limit)
    return cues


def transcribe_chunk(model, chunk, offset: float, args):
    """Run Whisper on one audio chunk and return raw cue chunks with time offset."""
    seg_iter, _info = model.transcribe(
        chunk,
        language=args.lang,
        beam_size=args.beam,
        vad_filter=False,
        condition_on_previous_text=False,
        temperature=0.0,
        word_timestamps=True,
    )
    raw_chunks = []
    segments = 0
    filtered = 0
    for seg in seg_iter:
        text = seg.text.strip()
        if not text:
            continue
        segments += 1
        duration = seg.end - seg.start
        if is_hallucination(text) or is_moan_wall(text) or is_long_repetitive(text, duration):
            filtered += 1
            continue
        words = [
            {"w": w.word, "s": w.start + offset, "e": w.end + offset}
            for w in (seg.words or []) if w.word.strip()
        ]
        if not words:
            continue
        raw_chunks.extend(split_segment(words, args.max_chars, args.max_dur, args.gap_split))
    return raw_chunks, segments, filtered


def vad_regions(audio, slice_sec: float = 300.0):
    """Silero VAD over the audio in slices (full-length call allocates ~0.6 GB)."""
    options = VadOptions(threshold=0.35, min_speech_duration_ms=200,
                         min_silence_duration_ms=400, speech_pad_ms=50)
    total = len(audio) / float(SAMPLE_RATE)
    raw = []
    offset = 0.0
    while offset < total:
        chunk = audio[int(offset * SAMPLE_RATE):int(min(total, offset + slice_sec) * SAMPLE_RATE)]
        for seg in get_speech_timestamps(chunk, options):
            raw.append((offset + seg["start"] / SAMPLE_RATE, offset + seg["end"] / SAMPLE_RATE))
        offset += slice_sec
    merged = []
    for s, e in sorted(raw):
        if merged and s <= merged[-1][1] + 0.5:
            merged[-1] = (merged[-1][0], max(merged[-1][1], e))
        else:
            merged.append((s, e))
    return merged


def find_uncovered_regions(audio, cues, min_len: float):
    """VAD speech regions not covered by existing cues (gap recovery)."""
    uncovered = []
    for a0, b0 in vad_regions(audio):
        pos = a0
        overlaps = sorted(
            (max(c["s"], a0), min(c["e"], b0))
            for c in cues if c["e"] > a0 and c["s"] < b0
        )
        for a, b in overlaps:
            if a - pos >= 0.7:
                uncovered.append((pos, a))
            pos = max(pos, b)
        if b0 - pos >= 0.7:
            uncovered.append((pos, b0))
    uncovered.sort()
    merged = []
    for s, e in uncovered:
        if merged and s - merged[-1][1] <= 0.6:
            merged[-1] = (merged[-1][0], max(merged[-1][1], e))
        else:
            merged.append((s, e))
    return [(s, e) for s, e in merged if e - s >= min_len]


def main() -> None:
    parser = argparse.ArgumentParser(description="video/audio -> SRT (word-level cues)")
    parser.add_argument("input", help="video or audio file")
    parser.add_argument("-o", "--output", help="output .srt (default: next to input)")
    parser.add_argument("--model", default=DEFAULT_MODEL, help="model dir or name")
    parser.add_argument("--lang", default="ja")
    parser.add_argument("--device", default="cuda", choices=("cuda", "cpu"))
    parser.add_argument("--compute", default="float16",
                        choices=("float16", "int8_float16", "int8", "float32"))
    parser.add_argument("--beam", type=int, default=5)
    parser.add_argument("--chunk", type=float, default=480.0, help="ASR chunk seconds")
    parser.add_argument("--lead", type=float, default=0.15)
    parser.add_argument("--hold", type=float, default=0.35)
    parser.add_argument("--gap", type=float, default=0.04)
    parser.add_argument("--min-dur", type=float, default=0.9)
    parser.add_argument("--max-dur", type=float, default=6.5)
    parser.add_argument("--max-chars", type=int, default=22)
    parser.add_argument("--gap-split", type=float, default=0.45)
    parser.add_argument("--no-gap-recovery", action="store_true",
                        help="skip the VAD gap-recovery pass")
    parser.add_argument("--recover-min-gap", type=float, default=0.7,
                        help="minimum uncovered speech seconds to re-transcribe")
    args = parser.parse_args()

    source = Path(args.input)
    if not source.is_file():
        sys.exit(f"input not found: {source}")
    target = Path(args.output) if args.output else source.with_suffix(".srt")

    started = time.time()
    audio = decode_audio(str(source), sampling_rate=SAMPLE_RATE)
    model = WhisperModel(
        args.model, device=args.device, compute_type=args.compute,
        cpu_threads=8 if args.device == "cpu" else 0,
    )

    total = len(audio) / float(SAMPLE_RATE)
    raw_chunks = []
    segments = 0
    filtered = 0
    offset = 0.0
    while offset < total:
        chunk = audio[int(offset * SAMPLE_RATE):int(min(total, offset + args.chunk) * SAMPLE_RATE)]
        chunk_raw, chunk_segs, chunk_filtered = transcribe_chunk(model, chunk, offset, args)
        raw_chunks.extend(chunk_raw)
        segments += chunk_segs
        filtered += chunk_filtered
        offset += args.chunk

    cues = clamp_cues(to_cues(raw_chunks, args.lead, args.hold), args.gap, args.min_dur, args.max_dur)

    recovered_cues = 0
    gaps = []
    if not args.no_gap_recovery:
        gaps = find_uncovered_regions(audio, cues, args.recover_min_gap)
        rec_raw = []
        for gs, ge in gaps:
            a = max(0.0, gs - 0.4)
            b = min(total, ge + 0.4)
            chunk = audio[int(a * SAMPLE_RATE):int(b * SAMPLE_RATE)]
            chunk_raw, chunk_segs, chunk_filtered = transcribe_chunk(model, chunk, a, args)
            segments += chunk_segs
            filtered += chunk_filtered
            # keep only recovered chunks that do not collide with an existing cue
            for rc in to_cues(chunk_raw, args.lead, args.hold):
                conflict = any(
                    min(rc["e"], mc["e"]) - max(rc["s"], mc["s"]) > 0.3
                    for mc in cues
                )
                if not conflict:
                    rec_raw.append(rc)
        recovered_cues = len(rec_raw)
        cues = clamp_cues(cues + rec_raw, args.gap, args.min_dur, args.max_dur)

    lines = []
    for index, cue in enumerate(cues, 1):
        lines.append(f"{index}\n{fmt_time(cue['s'])} --> {fmt_time(cue['e'])}\n{cue['text']}\n")
    target.write_text("\n".join(lines), encoding="utf-8")
    print(f"OK {target} | cues={len(cues)} | segments={segments} | filtered={filtered} "
          f"| gaps={len(gaps)} recovered={recovered_cues} "
          f"| audio={total:.0f}s | elapsed={time.time() - started:.1f}s")


if __name__ == "__main__":
    main()
