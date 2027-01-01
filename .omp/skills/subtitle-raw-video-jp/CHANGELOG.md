# Subtitle raw-video-jp — tech stack versions

## 1.1.0 — 2027-01-01

Gap recovery: after the main word-level pass and cue build, Silero VAD
(`threshold=0.35, min_speech=200ms, min_silence=400ms, pad=50ms`) finds speech
regions with no cue coverage (uncovered >= 0.7 s, merged when <= 0.6 s apart).
Each uncovered region is re-transcribed locally (same large-v3 config,
`vad_filter=False`, `word_timestamps=True`), filtered/split with the same
rules, dropped if it collides with an existing cue (>0.3 s overlap), then all
cues are clamped again.

Why: on `IDPC-061` the long no-VAD pass hallucinated `ご視聴ありがとうございました`
over the 127-145 s conversation (dropped by the hallucination filter), leaving
a 20.7 s dialogue block missing; smaller spoken lines (お待ちしております,
えぇ、やっちゃった, え、ちょっと、え、このオフィス, すげぇ) were missed too.
VAD audit found 15 uncovered regions / 44.3 s total; the recovery pass restores
the dialogue without touching the main pass timing.

New flags in `transcribe.py`: `--no-gap-recovery`, `--recover-min-gap 0.7`.
VAD runs in 300 s slices (`vad_regions`): the full-length Silero call allocates
~0.6 GB in one array and failed after the model was already loaded.

Verified on `IDPC-061` (full video, 311 s ASR):
- main pass 1053 segments, filtered 50; 49 uncovered gaps; **41 cues recovered**
  -> 1149 cues total (was 1108 in 1.0.0). The 123-151 s conversation block is
  back, plus `お待ちしております` (192 s), `えぇ、やっちゃった` (490 s),
  `え、ちょっと、え、このオフィス` (500 s), `すげぇ` (953 s).
- VAD audit before -> after: uncovered regions 15 -> 10, uncovered seconds
  44.3 -> 12.2. Remaining small leftovers are mostly non-speech blips
  (re-transcribe returns empty) or short lines skipped by the >0.3 s collision
  guard; lower `--recover-min-gap` or widen collision tolerance if needed.
- EN translation via Qwen2.5-7B (144 s) and VI via Google (41 s), 1149/1149/1149
  cues; FCE + lint (227 issues, mostly minor spacing/length).

## 1.0.0 — 2027-01-01

Verified on `IDPC-061` (136 min, EN): 1108 cues, lip/voice sync good.

Pipeline:
1. ASR: `faster-whisper` 1.2.1 + CTranslate2 4.9.5, model `Systran/faster-whisper-large-v3`
   (CUDA float16), `vad_filter=False`, `word_timestamps=True`, 480 s chunks,
   beam 5, `condition_on_previous_text=False`, `temperature=0`.
2. Cue builder (in `transcribe.py`): split at sentence punctuation / pause
   >= 0.45 s / 22 chars / 6.5 s; lead 0.15 s, hold 0.35 s, gap 0.04 s,
   min duration 0.9 s, max 6.5 s; filters: hallucinations
   (`ご視聴|チャンネル|登録|次回予告|字幕`), moan walls, long repetitive
   segments (>8 s, <=8 unique chars, repeat ratio >=2.5).
3. Translation: Subtitle Edit `seconv` 5.5.0, engine `llamacpp-advanced`,
   llama.cpp b13880 (CUDA 13.5) + `Qwen2.5-7B-Instruct-Q4_K_M`,
   `--translate-batch-size:1 --translate-history:10 --translate-formality:informal`,
   synopsis, ctx 16384. Target `ja` skips translation.
4. Polish: `seconv` Fix Common Errors timing rules
   (`FixLongDisplayTimes,FixShortDisplayTimes,FixShortGaps,FixOverlappingDisplayTimes`)
   + `seconv lint`; review in Subtitle Edit GUI.

Environment pins:
- Python 3.13 venv at `<tool home>\venv`
- `faster-whisper` 1.2.1, `ctranslate2` 4.9.5, `av<16` (PyAV 19 `metadata_errors` break)
- `nvidia-cublas-cu12` 12.9.2.10, `nvidia-cudnn-cu12` 9.29.0.40
- `Subtitle Edit` 5.5.0.0 (`Nikse.SubtitleEdit`), `seconv` v5.5.0
- `llama.cpp` b13880, `Qwen2.5-7B-Instruct-Q4_K_M.gguf` (bartowski)
- `llmfit` v1.1.28 (optional benchmark, not part of subtitle output)

Rejected in this version (and why):
- Silero VAD filter: false-positives on music/moans, stretches segment
  timestamps (observed 30 s early) and drops dialogue.
- `kotoba-whisper-v2.0-faster`: text strong but `alignment_heads` copied from
  large-v3 on a 2-layer distil decoder -> CTranslate2 `align()` access
  violation (`0xC0000005`) when `word_timestamps=True`.
- CrispASR + wav2vec2 JA forced alignment (`seconv improve-time-codes`):
  kana-only aligner vocab vs kanji text; max-shift 1 s; 181/277 cues unchanged.
- Translation with `--translate-batch-size:8`: 7B model dropped a line, every
  following cue shifted by one.
