#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
    "") full=true ;;
    --unit) full=false ;;
    *) echo "Usage: ./Tests/test.sh [--unit]" >&2; exit 2 ;;
esac
[[ -f .build/runtime/lib/libsherpa-onnx-c-api.dylib ]] || ./scripts/deps.sh
suites=(FlowPauseTests SkydiveTests SuffixTests ReturnGateTests)
if "$full"; then
    [[ -f .build/samples/Tessa-no12.aiff ]] || ./Tests/voices.sh
    [[ -f .build/phrases/Paulina-sky.aiff ]] || ./Tests/closing-phrases.sh
    [[ -f .build/enter/samples/Tessa-no10.aiff ]] || ./Tests/enter-voices.sh
    [[ -f .build/conversation/Tessa-prompt.aiff ]] || ./Tests/conversation-voices.sh
    suites+=(ConversationPhraseTests PhraseTests DetectorTests ContinuousTests EnterTests Benchmark)
fi
source scripts/flags.sh
for suite in "${suites[@]}"; do
    "$swiftc" "${flags[@]}" -O -Xlinker -rpath -Xlinker "$PWD/.build/runtime/lib" Sources/Detector.swift Sources/FlowPause.swift Sources/StopSuffix.swift Sources/ReturnGate.swift Sources/SkydiveVoice.swift Sources/VoiceControl.swift Sources/Actions.swift "Tests/$suite.swift" -o ".build/$suite"
    ".build/$suite" 2>".build/$suite.log" || { tail -10 ".build/$suite.log"; exit 1; }
done
