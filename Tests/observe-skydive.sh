#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/flags.sh
"$swiftc" "${flags[@]}" -Xlinker -rpath -Xlinker "$PWD/.build/runtime/lib" \
  Sources/{Detector,Actions,SkydiveVoice,VoiceControl}.swift Tests/ObserveSkydive.swift -o .build/observe-skydive
exec .build/observe-skydive
