#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/phrases
for v in Samantha Karen Daniel Tessa Moira; do
    say -v "$v" -o ".build/phrases/$v-end.aiff" "Hello there, stop flow"
    say -v "$v" -o ".build/phrases/$v-fast.aiff" -r 199 "This is a quick test stop flow"
    say -v "$v" -o ".build/phrases/$v-double.aiff" "Hello, stop flow, stop flow"
    say -v "$v" -o ".build/phrases/$v-sky.aiff" -r 206 "Open Skydive"
    say -v "$v" -o ".build/phrases/$v-mention.aiff" "The phrase stop flow is really important."
done
say -v Paulina -o ".build/phrases/Paulina-sky.aiff" "Ópen scái dáiv"
