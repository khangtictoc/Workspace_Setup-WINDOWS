---
name: subtitle-raw-video-jp
description: Generate accurate subtitles for a raw Japanese video (default output English). Checks hardware and missing tools, installs/repairs the local pipeline (Subtitle Edit + seconv + faster-whisper large-v3 word-level ASR + llama.cpp/Qwen2.5 translation), offers a dry-run model plan (recommended vs higher-quality tier), and supports picking the output subtitle language.
---

# Subtitle raw JP video

Tech stack version: see `CHANGELOG.md` (current: **1.1.0**).

Turns a raw (unsubtitled) Japanese video into subtitles with a local pipeline:

1. **Transcribe + build cues** — `transcribe.py`: faster-whisper **large-v3**, **VAD off**, `word_timestamps=True`, 480s chunks, CUDA. Cues are built from word timestamps: split at sentence punctuation, pauses >= 0.45s or 22 chars; lead 0.15s / hold 0.35s / gap 0.04s / min 0.9s / max 6.5s; filters drop hallucinations (`ご視聴…`, `次回予告`) and moan walls / long repetitive segments.
   **Gap recovery (1.1.0):** Silero VAD (`threshold=0.35`, min_speech 200ms, min_silence 400ms) finds speech regions not covered by any cue (>= 0.7s); each is re-transcribed locally with word timestamps and merged back (skipped if it collides >0.3s with an existing cue). Fixes dialogue blocks lost to long-pass hallucinations / filters (20.7s block on the test video). Disable with `--no-gap-recovery`; tune with `--recover-min-gap`.
2. **Translate** — local LLM (llama.cpp `llama-server` + Qwen2.5-Instruct) through Subtitle Edit's `seconv ... --translate-engine:llamacpp-advanced` (batch 1, history 10, synopsis).
3. **Polish** — Subtitle Edit Fix Common Errors timing rules + `seconv lint`; optional open in Subtitle Edit.

Default output: **English**. Default editor/tooling: **Subtitle Edit**.

## When to use

- User has a raw Japanese video and wants subtitles (default English).
- User asks to check / install / repair this subtitle pipeline on this PC.
- User wants another output subtitle language (`-Target vi`, `ja`, ...).

## Scripts

Bundled in this skill directory:

- `subtitle-raw-video-jp.ps1` — check / setup / run / benchmark orchestrator (PowerShell 5.1).
- `transcribe.py` — faster-whisper helper (ASR + word-level cue builder), copied into the tool home during setup.

Run from the repo root:

```powershell
# 1. Dry run (default action): hardware, installed/missing components, model plan
powershell -NoProfile -ExecutionPolicy Bypass -File .\.omp\skills\subtitle-raw-video-jp\subtitle-raw-video-jp.ps1 -Action Check

# 2. Preview setup without changes (same report, no installs)
powershell -NoProfile -ExecutionPolicy Bypass -File .\.omp\skills\subtitle-raw-video-jp\subtitle-raw-video-jp.ps1 -Action Setup -DryRun

# 3. Install missing components (only after user confirms)
powershell -NoProfile -ExecutionPolicy Bypass -File .\.omp\skills\subtitle-raw-video-jp\subtitle-raw-video-jp.ps1 -Action Setup -Target en -ModelProfile balanced

# 4. Process a video -> <video>.<lang>.srt next to the video
powershell -NoProfile -ExecutionPolicy Bypass -File .\.omp\skills\subtitle-raw-video-jp\subtitle-raw-video-jp.ps1 -Action Run -InputPath "D:\Videos\film.mp4" -Target en -ModelProfile balanced

# Optional: llmfit benchmark (real tok/s) - install/report/run
powershell -NoProfile -ExecutionPolicy Bypass -File .\.omp\skills\subtitle-raw-video-jp\subtitle-raw-video-jp.ps1 -Action Check -UseLlmfit
powershell -NoProfile -ExecutionPolicy Bypass -File .\.omp\skills\subtitle-raw-video-jp\subtitle-raw-video-jp.ps1 -Action Setup -UseLlmfit
powershell -NoProfile -ExecutionPolicy Bypass -File .\.omp\skills\subtitle-raw-video-jp\subtitle-raw-video-jp.ps1 -Action Benchmark
powershell -NoProfile -ExecutionPolicy Bypass -File .\.omp\skills\subtitle-raw-video-jp\subtitle-raw-video-jp.ps1 -Action Benchmark -InputPath "D:\AI\whisper\models\some-model.gguf"
```

Flags: `-Action Check|Setup|Run|Benchmark`, `-InputPath <file>` (video for Run; .gguf for Benchmark), `-Target <code>` (default `en`), `-ModelProfile balanced|quality` (alias `-Profile`), `-ToolHome <dir>` (default `D:\AI\whisper`), `-DryRun`, `-OpenInSubtitleEdit`, `-UseLlmfit`, `-Port <n>` (default 8099), `-Synopsis "<text>"`.

## Workflow rules (agent)

1. **Always run `-Action Check` first.** It is a dry run: it makes no changes. Show the user:
   - detected hardware (GPU/VRAM/CUDA, RAM, CPU, free disk),
   - installed vs missing components (including the large-v3 ASR model),
   - the **recommended model for this PC** (balanced tier) and the **higher-quality alternative** (quality tier: larger LLM, more VRAM/RAM and much more time),
   - estimated download size.
2. **Confirm with the user before installing models** (use the `ask` tool). Do not run `-Action Setup` without confirmation. `-Action Setup -DryRun` previews without touching disk.
3. **Output subtitle language is selectable:** pass `-Target <code>` (default `en`).
   - `-Target ja` → transcript + word-level cues only; no LLM/llama.cpp/model download or translation.
   - Any other code (`en`, `vi`, ...) → uses the multilingual Qwen2.5 translation model for that language.
   - Changing `-Target` or `-ModelProfile` changes the plan; re-run Check and confirm before Setup.
4. **Run** only after Check shows everything installed. `-OpenInSubtitleEdit` opens the final SRT in Subtitle Edit.
5. **After Run** report: cue count (must match between JA and translated), lint count, and review notes. Warn that the 7B LLM can misread names/pronouns, Japanese ASR errors propagate into translations, and the 22-char split can leave fragments (e.g. `ください` → "Sure") — review/fix in Subtitle Edit before shipping.
6. **llmfit benchmark is optional** (default remains the knowledge-based tier table):
   - `-Action Check -UseLlmfit` shows llmfit's own hardware readout and its estimate for the planned model.
   - `-Action Setup -UseLlmfit` installs llmfit into `<home>\llmfit`.
   - `-Action Benchmark [-InputPath <model.gguf>]` starts llama-server with the model (default: planned Qwen) and runs `llmfit bench` for real tok/s; saves `<model>.llmfit-bench.json` next to the model.
   - `-Action Run -UseLlmfit` runs the same bench while llama-server is up during translation.
   - llmfit covers text LLMs (incl. multimodal LLMs and embedding models). It does **not** cover image-generation (Stable Diffusion/Flux) or audio (Whisper/TTS) models — use it for the translator model only.

## Model tiers

| Detected VRAM | balanced (default) | quality (higher quality, slower) |
|---|---|---|
| ≥ 12 GB | Qwen2.5-14B-Instruct Q4_K_M (~9 GB) | Qwen2.5-32B-Instruct Q4_K_M (~19.8 GB) |
| ≥ 6 GB | Qwen2.5-7B-Instruct Q4_K_M (~4.7 GB) | Qwen2.5-14B-Instruct Q4_K_M (~9 GB) |
| < 6 GB / CPU only | Qwen2.5-3B-Instruct Q4_K_M (~1.9 GB) | Qwen2.5-7B-Instruct Q4_K_M (~4.7 GB) |

- ASR is always `Systran/faster-whisper-large-v3` (~3 GB), independent of tier.
- When the quality model exceeds GPU VRAM, llama-server partially offloads to CPU: slower and more RAM, but no extra setup.
- `-Target ja` skips the translator tier entirely.

## Components installed

Tool home defaults to `D:\AI\whisper`:

| Component | Location |
|---|---|
| Subtitle Edit (GUI) | `C:\Program Files\Subtitle Edit\SubtitleEdit.exe` (winget `Nikse.SubtitleEdit`) |
| seconv CLI v5.5.0 | `<home>\seconv\seconv.exe` |
| Python venv + faster-whisper + CUDA libs (`av<16`) | `<home>\venv` |
| faster-whisper-large-v3 | `<home>\models\faster-whisper-large-v3` |
| transcribe.py / transcribe.cmd | `<home>\transcribe.py`, `<home>\transcribe.cmd` |
| llama.cpp build b13880 | `<home>\seconv\llama.cpp\llama-server.exe` |
| Qwen2.5-<size>-Instruct Q4_K_M | `<home>\models\Qwen2.5-<size>-Instruct-Q4_K_M.gguf` |
| llmfit v1.1.28 (optional, with `-UseLlmfit`) | `<home>\llmfit\...\llmfit.exe` |

Setup is idempotent: existing components are skipped; it picks CUDA/Vulkan/CPU builds from the detected GPU and driver.

## Rules and caveats (learned the hard way)

- **Never turn VAD on for this content.** Silero VAD false-positives on background music / moans, slices audio into long regions and makes Whisper stretch segment timestamps across them (observed: a cue shown 30 s early) while dropping real dialogue (277 cues instead of 1108 on the test video). `transcribe.py` always uses `vad_filter=False`.
- **No forced-alignment step.** The old `seconv improve-time-codes` + CrispASR + wav2vec2 JA aligner was removed: kana-only aligner vocab vs kanji text left 181/277 cues untouched, max-shift 1 s capped corrections, and the original timestamps were off by up to 30 s.
- **large-v3 word timestamps need alignment heads.** `kotoba-whisper-v2.0-faster` ct2 build crashes (access violation) when `word_timestamps=True`; large-v3 works.
- **Chunk the audio (480 s).** Full-length no-VAD word alignment tried a 2.4 GiB allocation on a 136-min file and failed.
- Cue builder knobs (`transcribe.py`): `--lead 0.15`, `--hold 0.35`, `--gap 0.04`, `--min-dur 0.9`, `--max-dur 6.5`, `--max-chars 22`, `--gap-split 0.45`; filters: BAD_TEXT_RE (`ご視聴`, `チャンネル`, `登録`, `次回予告`, `字幕`), moan walls, long repetitive segments.
- The long no-VAD pass can hallucinate a phrase over a whole dialogue block (observed: `ご視聴ありがとうございました` spanning 127-145s) and the filter then drops real lines. The VAD gap-recovery pass restores them; if a user still reports missing lines, check uncovered VAD regions (`--recover-min-gap` lower, e.g. 0.4) before assuming ASR missed them.
- Recovery window re-transcribes with a ±0.4s pad; recovered cues are skipped when they overlap an existing cue by >0.3s, so main-pass timing wins.
- Default output subtitle: English. Default editor: Subtitle Edit. Default model profile: balanced.
- Never download models before the user confirms the Check output.
- Winget install of Subtitle Edit may show a UAC prompt; the user must accept it.
- `av<16` is pinned because PyAV 19 removed the `metadata_errors` argument used by faster-whisper 1.2.x; `transcribe.py` registers pip-installed CUDA DLL dirs before importing ctranslate2.
- Translation must use `--translate-batch-size:1` (+ `--translate-history:10`): with batch > 1 the 7B model can drop a line and shift every following cue (observed).
- `seconv` translation writes `--output-filename` relative to the current directory; the script handles this by changing directory first.
- Do not commit or push unless the user asks.
