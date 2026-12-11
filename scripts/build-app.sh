#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Diskette"
BUNDLE_ID="com.diskette.app"
APP_BUNDLE="${ROOT_DIR}/build/${APP_NAME}.app"

main() {
    build_rust_core
    build_swift_binary
    assemble_app_bundle
    echo "Built ${APP_BUNDLE}"
}

build_rust_core() {
    cargo build --release --manifest-path "${ROOT_DIR}/rust/diskette-core/Cargo.toml"
}

build_swift_binary() {
    swift build -c release --package-path "${ROOT_DIR}" --product "${APP_NAME}"
}

assemble_app_bundle() {
    local bin_dir
    bin_dir="$(swift build -c release --package-path "${ROOT_DIR}" --show-bin-path)"
    local executable="${bin_dir}/${APP_NAME}"

    rm -rf "${APP_BUNDLE}"
    mkdir -p "${APP_BUNDLE}/Contents/MacOS"
    mkdir -p "${APP_BUNDLE}/Contents/Resources"

    cp "${executable}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
    write_info_plist "${APP_BUNDLE}/Contents/Info.plist"
    codesign --force --deep --sign - "${APP_BUNDLE}" >/dev/null 2>&1 || true
}

write_info_plist() {
    local plist_path="$1"
    cat > "${plist_path}" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF
}

main "$@"
