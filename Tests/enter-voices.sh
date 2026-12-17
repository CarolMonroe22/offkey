#!/bin/bash
# Synthetic voice only. Rendering goes straight to AIFF files without playback.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/enter/samples
sample() {
    local path=".build/enter/samples/$voice-$1.aiff"
    /usr/bin/say -v "$voice" -o "$path" "$2"
    /usr/bin/afinfo "$path" | grep -Eq 'audio bytes: [1-9]' || { echo "Empty sample: $path"; exit 1; }
}
for voice in Samantha Daniel Karen Moira Tessa; do
    sample enter "Enter"
    sample no1 "Center"
    sample no2 "Winter"
    sample no3 "Internet"
    sample no4 "Please enter your name"
    sample no5 "Enter the building"
    sample no6 "Press enter"
    sample no7 "I need to enter that address"
    sample no8 "Inter"
    sample no9 "Dinner"
    sample no10 "Enterprise"
done
