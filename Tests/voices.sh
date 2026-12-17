#!/bin/bash
# Generate synthetic commands directly to disk, without playback or microphone input.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/samples
sample() {
    local name="$1" phrase="$2" target=".build/samples/$voice-$1.aiff"
    /usr/bin/say -v "$voice" -o "$target" "$phrase"
    /usr/bin/afinfo "$target" | grep -Eq 'audio bytes: [1-9]' || { echo "Empty sample: $name"; exit 1; }
}
for voice in Samantha Daniel Karen Moira Tessa; do
    sample start "Whisper Flow"
    sample sky "Open Sky Dive"
    sample sky2 "Open Skydive"
    sample stop "Stop Flow"
    sample no1 "Open sky"
    sample no2 "Whisper"
    sample no3 "Open Safari"
    sample no4 "Whisper slowly"
    sample no5 "The workflow is ready when you are."
    sample no6 "Skydive"
    sample no7 "I use Whisper Flow to dictate text."
    sample no8 "Can you open Skydive for me?"
    sample no9 "Please stop recording"
    sample no10 "I really like Whisper Flow"
    sample no11 "Whisper Flow is a dictation app"
    sample no12 "Open Skydive settings"
done
