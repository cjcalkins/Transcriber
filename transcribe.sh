#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ── Clean up any existing transcription/summary .txt files (recursive) ──────
mapfile -t TXT_FILES < <(find . -type f -iname "* - Transcribed by AI.txt" -o -type f -iname "* - Summary.txt" | sort)

if [[ ${#TXT_FILES[@]} -gt 0 ]]; then
    echo "Deleting ${#TXT_FILES[@]} existing transcription/summary .txt file(s)..."
    for TXT in "${TXT_FILES[@]}"; do
        rm -f "$TXT"
        echo "   🗑 Deleted: $TXT"
    done
    echo ""
fi

# ── Find audio files (recursive) ────────────────────────────────────────────
mapfile -t AUDIO_FILES < <(find . -type f \( -iname "*.mp3" -o -iname "*.wav" \) | sort)

if [[ ${#AUDIO_FILES[@]} -eq 0 ]]; then
    echo "No .mp3 or .wav files found under the current directory."
    exit 1
fi

echo "Found ${#AUDIO_FILES[@]} audio file(s) to transcribe."
echo ""

# ── Process each file ───────────────────────────────────────────────────────
for FILEPATH in "${AUDIO_FILES[@]}"; do
    # Resolve absolute path and directory
    ABS_FILEPATH="$(cd "$(dirname "$FILEPATH")" && pwd)/$(basename "$FILEPATH")"
    FILE_DIR="$(dirname "$ABS_FILEPATH")"
    FILENAME="$(basename "$ABS_FILEPATH")"
    BASENAME="${FILENAME%.*}"
    EXT="${FILENAME##*.}"

    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "📁 Directory : $FILE_DIR"
    echo "🎵 File      : $FILENAME"
    echo ""

    # ── Clean audio before transcription ────────────────────────────────────
    echo "▶ Cleaning audio: $FILENAME"
    CLEANED_FILENAME="${BASENAME}_cleaned.${EXT}"
    CLEANED_FILEPATH="${FILE_DIR}/${CLEANED_FILENAME}"
    USE_FILE="$FILENAME"
    USE_FILEPATH="$ABS_FILEPATH"
    if ffmpeg -y -i "$ABS_FILEPATH" -af "afftdn=nf=-25,highpass=f=80,lowpass=f=8000" "$CLEANED_FILEPATH" 2>/dev/null; then
        echo "   ✔ Cleaned copy created: $CLEANED_FILENAME"
        rm -f "$ABS_FILEPATH"
        echo "   🗑 Deleted original: $FILENAME"
        USE_FILE="$CLEANED_FILENAME"
        USE_FILEPATH="$CLEANED_FILEPATH"
    else
        rm -f "$CLEANED_FILEPATH"
        echo "   ⚠ Warning: FFmpeg cleaning failed for $FILENAME — transcribing original."
    fi

    echo "▶ Transcribing: $USE_FILE"

    # Run Whisper via Docker, mounting the file's own directory as /data
    docker run --gpus all \
        -v "${FILE_DIR}":/data \
        -v "${SCRIPT_DIR}/whisper-cache":/root/.cache \
        onerahmet/openai-whisper-asr-webservice:v1.4.1-gpu \
        whisper "/data/$USE_FILE" --model small --output_dir /data/

    # ── Delete the cleaned audio file now that transcription is done ─────────
    rm -f "$USE_FILEPATH"
    echo "   🗑 Deleted cleaned audio: $USE_FILE"

    # ── Rename Whisper output files (they land in FILE_DIR) ─────────────────
    # Whisper names outputs after the input file, so use USE_FILE's basename
    USE_BASENAME="${USE_FILE%.*}"
    RENAMED=0
    for OUT_EXT in txt srt vtt tsv json; do
        OUTPUT="${FILE_DIR}/${USE_BASENAME}.${OUT_EXT}"
        if [[ -f "$OUTPUT" ]]; then
            NEW_NAME="${FILE_DIR}/${BASENAME} - Transcribed by AI.${OUT_EXT}"
            mv "$OUTPUT" "$NEW_NAME"
            echo "   ✔ Saved: ${BASENAME} - Transcribed by AI.${OUT_EXT}"
            RENAMED=$((RENAMED + 1))
        fi
    done

    if [[ $RENAMED -eq 0 ]]; then
        echo "   ⚠ Warning: No output files found for $FILENAME — transcription may have failed."
    fi

    # ── Clean up: remove all non-.txt Whisper outputs (original stays) ───────
    for CLEANUP_EXT in srt vtt tsv json; do
        CLEANUP="${FILE_DIR}/${BASENAME} - Transcribed by AI.${CLEANUP_EXT}"
        if [[ -f "$CLEANUP" ]]; then
            rm -f "$CLEANUP"
            echo "   🗑 Deleted: $(basename "$CLEANUP")"
        fi
    done

    echo ""
done

echo "✅ Transcription pass complete."

# ── Summarize all transcribed .txt files (recursive) ─────────────────────────
echo ""
echo "Summarizing transcribed file(s)..."
echo ""

mapfile -t TRANSCRIPT_FILES < <(find . -type f -iname "* - Transcribed by AI.txt" | sort)

if [[ ${#TRANSCRIPT_FILES[@]} -eq 0 ]]; then
    echo "No transcription files found to summarize."
    exit 0
fi

for TRANSCRIPT in "${TRANSCRIPT_FILES[@]}"; do
    ABS_TRANSCRIPT="$(cd "$(dirname "$TRANSCRIPT")" && pwd)/$(basename "$TRANSCRIPT")"
    TRANSCRIPT_DIR="$(dirname "$ABS_TRANSCRIPT")"
    TRANSCRIPT_FILE="$(basename "$ABS_TRANSCRIPT")"
    BASE="${TRANSCRIPT_FILE% - Transcribed by AI.txt}"
    SUMMARY_FILE="${TRANSCRIPT_DIR}/${BASE} - Summary.txt"

    echo "▶ Summarizing: $TRANSCRIPT"

    content="You are a summarization assistant. Summarize ONLY the information contained in the following text. Do not add, infer, or invent any information not explicitly stated. Output 5 bullet points:\n\n$(cat "$ABS_TRANSCRIPT")"

    curl -s http://localhost:11434/api/generate -d "{
        \"model\": \"llama3.1\",
        \"prompt\": $(echo "$content" | jq -Rs .),
        \"options\": { \"temperature\": 0 },
        \"stream\": false
    }" | jq -r '.response' | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g; s/\r//g' > "$SUMMARY_FILE"

    echo "   ✔ Saved: $SUMMARY_FILE"
    echo ""
done

echo "🏁 All done."
