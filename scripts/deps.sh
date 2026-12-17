#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/{deps,model,runtime}
fetch() {
    local dest=".build/deps/$1" url="$2" digest="$3"
    if [[ ! -f "$dest" ]]; then
        curl --proto '=https' --proto-redir '=https' --fail --location --silent --show-error --max-time 150 "$url" -o "$dest.part"
        printf '%s  %s\n' "$digest" "$dest.part" | shasum -a 256 --check
        mv "$dest.part" "$dest"
    fi
    printf '%s  %s\n' "$digest" "$dest" | shasum -a 256 --check
}

base='https://github.com/k2-fsa/sherpa-onnx/releases/download'
fetch runtime.tar.bz2 "$base/v2.0.4/sherpa-onnx-v2.0.4-osx-arm64-shared-no-tts-lib.tar.bz2" 2862e2cbd00c5a94e1a939b48f56b9d15f3a7361535e63deb92937d1928539b5
fetch model.tar.bz2 "$base/kws-models/sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01.tar.bz2" f170013b4716e41b62b9bfd809687c207cef798ef9bc6534d524e17af9b6561a
fetch c-api.h 'https://raw.githubusercontent.com/k2-fsa/sherpa-onnx/v2.0.4/sherpa-onnx/c-api/c-api.h' 584fab7e0a2e5efc2655fcf181f5949bf2fb506fbec0994c042cdf57b3ed277b

tar -xjf .build/deps/runtime.tar.bz2 --strip-components 1 -C .build/runtime
tar -xjf .build/deps/model.tar.bz2 --strip-components 1 -C .build/model
