#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MACOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SDK_DIR="$(cd "$MACOS_DIR/.." && pwd)"
SOURCES_DIR="$MACOS_DIR/Sources/LabelPlusSDK"
PUBLIC_HEADERS_DIR="$SOURCES_DIR/include/LabelPlusSDK"
CORE_XCFRAMEWORK="$MACOS_DIR/Artifacts/LabelPlusSDKCore.xcframework"

HOST_ONLY=0
SKIP_RUST=0
for arg in "$@"; do
    case "$arg" in
        --host-only) HOST_ONLY=1 ;;
        --skip-rust) SKIP_RUST=1 ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

if [[ "$SKIP_RUST" -eq 0 && ! -d "$CORE_XCFRAMEWORK" ]]; then
    if [[ "$HOST_ONLY" -eq 1 ]]; then
        "$SCRIPT_DIR/build-rust-xcframework.sh" --host-only
    else
        "$SCRIPT_DIR/build-rust-xcframework.sh"
    fi
fi

CORE_LIB="$(find "$CORE_XCFRAMEWORK" -name 'liblabelplus_sdk.a' -print -quit)"
if [[ -z "$CORE_LIB" ]]; then
    echo "Missing liblabelplus_sdk.a inside $CORE_XCFRAMEWORK" >&2
    exit 1
fi

CORE_ARCHS=($(lipo -archs "$CORE_LIB"))
MACOS_SDK="$(xcrun --sdk macosx --show-sdk-path)"
MIN_MACOS="12.0"

STAGING_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGING_DIR"' EXIT

SLICE_BINS=()
for arch in "${CORE_ARCHS[@]}"; do
    OUT_SLICE="$STAGING_DIR/LabelPlusSDK-$arch"
    xcrun clang++ \
        -arch "$arch" \
        -isysroot "$MACOS_SDK" \
        -mmacosx-version-min="$MIN_MACOS" \
        -std=c++17 \
        -fobjc-arc \
        -fmodules \
        -O2 \
        -dynamiclib \
        -install_name "@rpath/LabelPlusSDK.framework/Versions/A/LabelPlusSDK" \
        -I"$SOURCES_DIR/include" \
        -I"$SDK_DIR/include" \
        "$SOURCES_DIR/LPError.mm" \
        "$SOURCES_DIR/LPLabel.mm" \
        "$SOURCES_DIR/LPPage.mm" \
        "$SOURCES_DIR/LPProject.mm" \
        "$SOURCES_DIR/LPTranslationLabel.mm" \
        "$SOURCES_DIR/LPProofreadLabel.mm" \
        "$SOURCES_DIR/LPProofreadPage.mm" \
        "$SOURCES_DIR/LPProofreadProject.mm" \
        "$CORE_LIB" \
        -framework Foundation \
        -o "$OUT_SLICE"
    SLICE_BINS+=("$OUT_SLICE")
done

FRAMEWORK_DIR="$STAGING_DIR/LabelPlusSDK.framework"
VERSION_DIR="$FRAMEWORK_DIR/Versions/A"
mkdir -p "$VERSION_DIR/Headers" "$VERSION_DIR/Modules" "$VERSION_DIR/Resources"

if [[ "${#SLICE_BINS[@]}" -eq 1 ]]; then
    cp "${SLICE_BINS[0]}" "$VERSION_DIR/LabelPlusSDK"
else
    lipo -create "${SLICE_BINS[@]}" -output "$VERSION_DIR/LabelPlusSDK"
fi

cp "$PUBLIC_HEADERS_DIR/"*.h "$VERSION_DIR/Headers/"

cat > "$VERSION_DIR/Modules/module.modulemap" <<'EOF'
framework module LabelPlusSDK {
    umbrella header "LabelPlusSDK.h"

    export *
    module * { export * }
}
EOF

cat > "$VERSION_DIR/Resources/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>LabelPlusSDK</string>
    <key>CFBundleIdentifier</key>
    <string>com.labelplusplus.LabelPlusSDK</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>LabelPlusSDK</string>
    <key>CFBundlePackageType</key>
    <string>FMWK</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>12.0</string>
</dict>
</plist>
EOF

ln -s A "$FRAMEWORK_DIR/Versions/Current"
ln -s Versions/Current/Headers "$FRAMEWORK_DIR/Headers"
ln -s Versions/Current/Modules "$FRAMEWORK_DIR/Modules"
ln -s Versions/Current/Resources "$FRAMEWORK_DIR/Resources"
ln -s Versions/Current/LabelPlusSDK "$FRAMEWORK_DIR/LabelPlusSDK"

OUT_XCFRAMEWORK="$MACOS_DIR/Artifacts/LabelPlusSDK.xcframework"
rm -rf "$OUT_XCFRAMEWORK"
xcodebuild -create-xcframework \
    -framework "$FRAMEWORK_DIR" \
    -output "$OUT_XCFRAMEWORK"

echo "Created $OUT_XCFRAMEWORK"
