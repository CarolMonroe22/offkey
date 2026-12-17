#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ "$(uname -m)" == arm64 ]] || { echo 'Apple Silicon required.'; exit 1; }
./scripts/deps.sh
source scripts/flags.sh
# Documents may be managed by File Provider, which adds Finder metadata.
# Sign the new bundle on a local volume first.
work="$(mktemp -d "${TMPDIR:-/tmp}/offkey.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
bundle="$work/Offkey.app"
app="$bundle/Contents"
mkdir -p "$app"/{MacOS,Resources,Frameworks}
"$swiftc" "${flags[@]}" -O -parse-as-library -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' Sources/*.swift -o "$app/MacOS/Offkey"
cp Info.plist "$app"
plutil -lint "$app/Info.plist"
cp .build/model/*.int8.onnx .build/model/tokens.txt Sources/keywords.txt "$app/Resources/"
cp .build/runtime/lib/{libonnxruntime,libsherpa-onnx-c-api}.dylib "$app/Frameworks/"
for lib in "$app"/Frameworks/*.dylib; do
    codesign --force --sign - --timestamp=none "$lib"
done
codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --deep --strict "$bundle"
ditto --norsrc "$bundle" "$PWD/Offkey.app"
codesign --verify --deep "$PWD/Offkey.app"
echo "$PWD/Offkey.app"
