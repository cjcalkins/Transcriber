#!/usr/bin/env bash
set -euo pipefail

# ── Clean up any existing .txt files ────────────────────────────────────────
mapfile -t TXT_FILES < <(find . -maxdepth 1 -type f -iname "*.txt" | sort)

if [[ ${#TXT_FILES[@]} -gt 0 ]]; then
    echo "Deleting ${#TXT_FILES[@]} existing .txt file(s)..."
    for TXT in "${TXT_FILES[@]}"; do
        rm -f "$TXT"
        echo "   🗑 Deleted: $(basename "$TXT")"
    done
    echo ""
fi

# ── Find audio files ────────────────────────────────────────────────────────
mapfile -t AUDIO_FILES < <(find . -maxdepth 1 -type f \( -iname "*.mp3" -o -iname "*.wav" \) | sort)

if [[ ${#AUDIO_FILES[@]} -eq 0 ]]; then
    echo "No .mp3 or .wav files found in the current directory."
    exit 1
fi

echo "Found ${#AUDIO_FILES[@]} audio file(s) to transcribe."
echo ""

# ── Process each file ───────────────────────────────────────────────────────
for FILEPATH in "${AUDIO_FILES[@]}"; do
    FILENAME=$(basename "$FILEPATH")
    BASENAME="${FILENAME%.*}"
    EXT="${FILENAME##*.}"

    # ── Clean audio before transcription ────────────────────────────────────
    echo "▶ Cleaning audio: $FILENAME"
    TMP_CLEANED="${BASENAME}_cleaned.${EXT}"
    if ffmpeg -y -i "$FILEPATH" -af "afftdn=nf=-25,highpass=f=80,lowpass=f=8000" "$TMP_CLEANED"; then
        mv "$TMP_CLEANED" "$FILEPATH"
        echo "   ✔ Cleaned: $FILENAME"
    else
        rm -f "$TMP_CLEANED"
        echo "   ⚠ Warning: FFmpeg cleaning failed for $FILENAME — proceeding with original."
    fi

    echo "▶ Transcribing: $FILENAME"

    # Run Whisper via Docker
    docker run --gpus all \
        -v "$(pwd)":/data \
        -v "$(pwd)/whisper-cache":/root/.cache \
        onerahmet/openai-whisper-asr-webservice:v1.4.1-gpu \
        whisper "/data/$FILENAME" --model small --output_dir /data/

    # ── Rename Whisper output files ─────────────────────────────────────────
    # Whisper produces: <basename>.txt, <basename>.srt, <basename>.vtt, etc.
    RENAMED=0
    for OUTPUT in "${BASENAME}".txt "${BASENAME}".srt "${BASENAME}".vtt "${BASENAME}".tsv "${BASENAME}".json; do
        if [[ -f "$OUTPUT" ]]; then
            OUT_EXT="${OUTPUT##*.}"
            NEW_NAME="${BASENAME} - Transcribed by AI.${OUT_EXT}"
            mv "$OUTPUT" "$NEW_NAME"
            echo "   ✔ Saved: $NEW_NAME"
            RENAMED=$((RENAMED + 1))
        fi
    done

    if [[ $RENAMED -eq 0 ]]; then
        echo "   ⚠ Warning: No output files found for $FILENAME — transcription may have failed."
    fi

    # ── Clean up: delete source audio and all non-.txt output files ─────────
    rm -f "$FILENAME"
    echo "   🗑 Deleted source: $FILENAME"

    for CLEANUP in "${BASENAME} - Transcribed by AI.srt" \
                   "${BASENAME} - Transcribed by AI.vtt" \
                   "${BASENAME} - Transcribed by AI.tsv" \
                   "${BASENAME} - Transcribed by AI.json"; do
        if [[ -f "$CLEANUP" ]]; then
            rm -f "$CLEANUP"
            echo "   🗑 Deleted: $CLEANUP"
        fi
    done

    echo ""
done

echo "Done."

# ── Summarize all transcribed .txt files ─────────────────────────────────────
echo ""
echo "Summarizing transcribed file(s)..."
echo ""

for file in *.txt; do
    [ -f "$file" ] || continue
    [[ "$file" == *" - Summary.txt" ]] && continue
    base="${file%.txt}"
    echo "▶ Summarizing: $file"

    content="You are a summarization assistant. Summarize ONLY the information contained in the following text. Do not add, infer, or invent any information not explicitly stated. Output 5 bullet points:\n\n$(cat "$file")"

    curl -s http://localhost:11434/api/generate -d "{
        \"model\": \"llama3.1\",
        \"prompt\": $(echo "$content" | jq -Rs .),
        \"options\": { \"temperature\": 0 },
        \"stream\": false
    }" | jq -r '.response' | sed 's/\x1b\[[0-9;]*[a-zA-Z]//g; s/\r//g' > "${base} - Summary.txt"

    echo "   ✔ Saved: ${base} - Summary.txt"
    echo ""
done

echo "All done."
