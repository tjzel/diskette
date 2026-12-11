#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Diskette"
BUNDLE_ID="com.diskette.app"
BUILD_DIR="${ROOT_DIR}/build"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
ICON_SVG="${ROOT_DIR}/designs/app-icon.svg"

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
    build_app_icon "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
    write_info_plist "${APP_BUNDLE}/Contents/Info.plist"
    codesign --force --deep --sign - "${APP_BUNDLE}" >/dev/null 2>&1 || true
}

build_app_icon() {
    local output_icns="$1"
    local iconset_dir="${BUILD_DIR}/AppIcon.iconset"
    local master_png="${BUILD_DIR}/app-icon.svg.png"

    rm -rf "${iconset_dir}" "${master_png}"
    mkdir -p "${iconset_dir}"

    qlmanage -t -s 1024 -o "${BUILD_DIR}" "${ICON_SVG}" >/dev/null 2>&1
    resize_icon "${master_png}" "${iconset_dir}/icon_16x16.png" 16
    resize_icon "${master_png}" "${iconset_dir}/icon_16x16@2x.png" 32
    resize_icon "${master_png}" "${iconset_dir}/icon_32x32.png" 32
    resize_icon "${master_png}" "${iconset_dir}/icon_32x32@2x.png" 64
    resize_icon "${master_png}" "${iconset_dir}/icon_128x128.png" 128
    resize_icon "${master_png}" "${iconset_dir}/icon_128x128@2x.png" 256
    resize_icon "${master_png}" "${iconset_dir}/icon_256x256.png" 256
    resize_icon "${master_png}" "${iconset_dir}/icon_256x256@2x.png" 512
    resize_icon "${master_png}" "${iconset_dir}/icon_512x512.png" 512
    cp "${master_png}" "${iconset_dir}/icon_512x512@2x.png"

    iconutil -c icns "${iconset_dir}" -o "${output_icns}"
    rm -rf "${iconset_dir}" "${master_png}"
}

resize_icon() {
    local src="$1"
    local dst="$2"
    local size="$3"
    sips -z "${size}" "${size}" "${src}" --out "${dst}" >/dev/null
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
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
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
