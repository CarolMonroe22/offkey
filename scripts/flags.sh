swiftc="$(xcrun --find swiftc)"
flags=(-swift-version 5 -target arm64-apple-macosx14.0 -sdk "$(xcrun --show-sdk-path)" -module-cache-path "$PWD/.build/swift-cache" -import-objc-header .build/deps/c-api.h -L .build/runtime/lib -lsherpa-onnx-c-api)
headers="$(dirname "$(dirname "$swiftc")")/include/swift"
if grep -qs 'module SwiftBridging ' "$headers/bridging.modulemap" && grep -qs 'module SwiftBridging ' "$headers/module.modulemap"; then
    : > .build/empty.modulemap
    printf '{"version":0,"roots":[{"type":"file","name":"%s","external-contents":"%s"}]}\n' "$headers/module.modulemap" "$PWD/.build/empty.modulemap" > .build/overlay.json
    flags+=(-vfsoverlay .build/overlay.json -Xcc -ivfsoverlay -Xcc .build/overlay.json)
fi
