# transcribe.sh

A local, automated pipeline that cleans audio files, transcribes them using OpenAI Whisper, and summarizes the transcripts using Ollama (llama3.1) — all running on your own machine.

---

## What It Does

For each `.mp3` or `.wav` file in the current directory, the script:

1. **Cleans the audio** — runs FFmpeg noise reduction, a high-pass filter (80 Hz), and a low-pass filter (8000 Hz) to improve transcription accuracy
2. **Transcribes** — uses the Whisper `small` model (via Docker) to produce a transcript
3. **Renames output** — saves the transcript as `<filename> - Transcribed by AI.txt`
4. **Cleans up** — deletes the source audio and all non-`.txt` Whisper outputs (`.srt`, `.vtt`, etc.)
5. **Summarizes** — sends each transcript to a local Ollama instance running `llama3.1` and saves a 5-bullet-point summary as `<filename> - Summary.txt`

---

## Requirements

| Dependency | Purpose |
|---|---|
| [FFmpeg](https://ffmpeg.org/) | Audio cleaning |
| [Docker](https://www.docker.com/) | Runs the Whisper container |
| NVIDIA GPU + `nvidia-container-toolkit` | GPU acceleration for Whisper |
| [Ollama](https://ollama.com/) | Local LLM for summarization |
| `llama3.1` model pulled in Ollama | The summarization model |
| `jq` | JSON handling for Ollama API calls |

### Pull the required model

```bash
ollama pull llama3.1
```

Ollama must be running locally and accessible at `http://localhost:11434`.

---

## Usage

Place one or more `.mp3` or `.wav` files in a directory, then run:

```bash
bash transcribe.sh
```

### Output files

For an input file named `interview.mp3`, the script produces:

```
interview - Transcribed by AI.txt
interview - Summary.txt
```

The source audio is deleted after transcription.

> **Note:** Any existing `.txt` files in the directory are deleted at the start of the script to avoid stale output.

---

## Configuration

| Setting | Where | Default |
|---|---|---|
| Whisper model size | `--model` flag in the Docker command | `small` |
| Whisper Docker image | `docker run` image name | `onerahmet/openai-whisper-asr-webservice:v1.4.1-gpu` |
| Whisper model cache | `./whisper-cache/` (auto-created) | `$(pwd)/whisper-cache` |
| Ollama model | `"model"` field in the `curl` payload | `llama3.1` |
| Summary length | Prompt instruction | 5 bullet points |
| LLM temperature | `"temperature"` in the `curl` payload | `0` (deterministic) |

To use a larger Whisper model for better accuracy, change `--model small` to `--model medium` or `--model large` in the `docker run` command.

---

## Notes

- The script uses `set -euo pipefail`, so it will exit immediately on any unhandled error.
- FFmpeg cleaning is best-effort — if it fails for a file, the script proceeds with the original audio and prints a warning.
- Whisper output files are expected in the current directory; the Docker container mounts `$(pwd)` as `/data`.
- Summarization uses temperature `0` for consistent, reproducible output.
