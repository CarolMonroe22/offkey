#!/bin/bash
# Generate synthetic samples directly to files. Never play audio.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/conversation
sample() {
    local file=".build/conversation/$voice-$1.aiff"
    /usr/bin/say -v "$voice" -o "$file" "$2"
    /usr/bin/afinfo "$file" | grep -Eq 'audio bytes: [1-9]' || { echo "Empty sample: $file"; exit 1; }
}
for voice in Samantha Daniel Karen Moira Tessa; do
    sample openFlow "Open Whisper Flow"
    sample closeFlow "Close Whisper Flow"
    sample keepListening "Keep listening"
    sample done "I'm done"
    sample openMention "Can you open Whisper Flow for me?"
    sample closeMention "When I close Whisper Flow I take a break."
    sample keepMention "Keep listening to the music."
    sample doneMention "I'm done with my meeting."
    sample almost "I'm almost done."
    sample opening "Open the window."
    sample closing "Close the window."
    sample notDone "I'm not done"
    sample hesListening "He's listening"
    sample listening "Listening"
    sample stillListening "Are you still listening?"
    sample question "Want me to keep listening?"
    sample prompt "Would you like to continue dictating?"
done
