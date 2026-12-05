#!/bin/bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="HP DeskJet Scanner"
APP_BUNDLE="${DIR}/${APP_NAME}.app"
CONTENTS="${APP_BUNDLE}/Contents"
MACOS="${CONTENTS}/MacOS"
RESOURCES="${CONTENTS}/Resources"
FRAMEWORKS="${CONTENTS}/Frameworks"

APP_VERSION="${APP_VERSION:-1.1.0}"
APP_BUILD="${APP_BUILD:-1}"
PACKAGE_RELEASE="${PACKAGE_RELEASE:-0}"

for arg in "$@"; do
    case "${arg}" in
        --package)
            PACKAGE_RELEASE=1
            ;;
        --version=*)
            APP_VERSION="${arg#*=}"
            APP_VERSION="${APP_VERSION#v}"
            ;;
        --build=*)
            APP_BUILD="${arg#*=}"
            ;;
        *)
            echo "Unknown argument: ${arg}" >&2
            exit 1
            ;;
    esac
done

# Prefer full Xcode over CommandLineTools so SwiftUI macros (SwiftUIMacros) are available
if [ -z "${DEVELOPER_DIR:-}" ]; then
    ACTIVE_DEV_DIR="$(xcode-select -p 2>/dev/null || true)"
    if [ "${ACTIVE_DEV_DIR}" = "/Library/Developer/CommandLineTools" ] && [ -d "/Applications/Xcode.app/Contents/Developer" ]; then
        export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
    fi
fi

if [ -z "${HOMEBREW_PREFIX:-}" ]; then
    if command -v brew >/dev/null 2>&1; then
        HOMEBREW_PREFIX="$(brew --prefix)"
    elif [ -d "/opt/homebrew" ]; then
        HOMEBREW_PREFIX="/opt/homebrew"
    else
        HOMEBREW_PREFIX="/usr/local"
    fi
fi
export HOMEBREW_PREFIX

echo "=== Building HPDeskJetScanner v${APP_VERSION} (${APP_BUILD}) ==="
echo "Xcode / SDK: $(xcrun --show-sdk-version 2>/dev/null || echo 'unknown')"
echo "Homebrew prefix: ${HOMEBREW_PREFIX}"

cd "${DIR}"
SWIFT_BUILD_ARGS=(-c release)
if [ "${SWIFTPM_DISABLE_SANDBOX:-0}" = "1" ]; then
    SWIFT_BUILD_ARGS+=(--disable-sandbox)
fi
swift build "${SWIFT_BUILD_ARGS[@]}"

BIN_PATH="$(swift build "${SWIFT_BUILD_ARGS[@]}" --show-bin-path)/HPDeskJetScanner"

echo "=== Creating App Bundle ==="
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS}" "${RESOURCES}" "${FRAMEWORKS}"

cp "${BIN_PATH}" "${MACOS}/HPDeskJetScanner"
chmod 755 "${MACOS}/HPDeskJetScanner"
cp "${DIR}/Resources/AppIcon.icns" "${RESOURCES}/AppIcon.icns"

# Bundle libusb-1.0.0.dylib and rewrite Mach-O paths so the app is standalone
LIBUSB_DEP="$(otool -L "${MACOS}/HPDeskJetScanner" | awk '/libusb-1\.0/ {print $1; exit}')"
if [ -z "${LIBUSB_DEP}" ]; then
    echo "Error: could not find libusb dependency in ${MACOS}/HPDeskJetScanner" >&2
    exit 1
fi

LIBUSB_SRC="${LIBUSB_DEP}"
if [ ! -f "${LIBUSB_SRC}" ]; then
    LIBUSB_SRC="${HOMEBREW_PREFIX}/lib/libusb-1.0.0.dylib"
fi
if [ ! -f "${LIBUSB_SRC}" ]; then
    LIBUSB_SRC="${HOMEBREW_PREFIX}/lib/libusb-1.0.dylib"
fi

LIBUSB_DEST="${FRAMEWORKS}/libusb-1.0.0.dylib"
cp -L "${LIBUSB_SRC}" "${LIBUSB_DEST}"
chmod 755 "${LIBUSB_DEST}"

install_name_tool -id "@executable_path/../Frameworks/libusb-1.0.0.dylib" "${LIBUSB_DEST}"
install_name_tool -change "${LIBUSB_DEP}" "@executable_path/../Frameworks/libusb-1.0.0.dylib" "${MACOS}/HPDeskJetScanner"
install_name_tool -delete_rpath "${HOMEBREW_PREFIX}/lib" "${MACOS}/HPDeskJetScanner" 2>/dev/null || true

cat << EOF > "${CONTENTS}/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>HP DeskJet Scanner</string>
    <key>CFBundleDisplayName</key>
    <string>HP DeskJet Scanner</string>
    <key>CFBundleIdentifier</key>
    <string>com.alttux.HPDeskJetScanner</string>
    <key>CFBundleVersion</key>
    <string>${APP_BUILD}</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleExecutable</key>
    <string>HPDeskJetScanner</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleSupportedPlatforms</key>
    <array>
        <string>MacOSX</string>
    </array>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
</dict>
</plist>
EOF

cat << 'EOF' > "${CONTENTS}/PkgInfo"
APPL????
EOF

echo "=== Codesigning App Bundle ==="
codesign --force --sign - "${LIBUSB_DEST}"
codesign --force --sign - "${MACOS}/HPDeskJetScanner"
codesign --force --sign - "${APP_BUNDLE}"

echo "=== Verifying App Bundle ==="
otool -L "${MACOS}/HPDeskJetScanner"
codesign --verify --deep --strict --verbose=2 "${APP_BUNDLE}"

if otool -L "${MACOS}/HPDeskJetScanner" | grep -E "(/opt/homebrew|/usr/local)" >/dev/null; then
    echo "Error: binary still links against external Homebrew paths!" >&2
    exit 1
fi

echo "=== Built ${APP_BUNDLE} successfully ==="

if [ "${PACKAGE_RELEASE}" = "1" ]; then
    ARCH="$(uname -m)"
    DIST_DIR="${DIR}/dist"
    rm -rf "${DIST_DIR}"
    mkdir -p "${DIST_DIR}"

    ZIP_NAME="HP-DeskJet-Scanner-${APP_VERSION}-macOS-${ARCH}.zip"
    DMG_NAME="HP-DeskJet-Scanner-${APP_VERSION}-macOS-${ARCH}.dmg"

    echo "=== Packaging ${ZIP_NAME} ==="
    ditto -c -k --keepParent "${APP_BUNDLE}" "${DIST_DIR}/${ZIP_NAME}"

    echo "=== Packaging ${DMG_NAME} ==="
    DMG_STAGE="${DIST_DIR}/dmg_stage"
    rm -rf "${DMG_STAGE}" "${DIST_DIR}/${DMG_NAME}"
    mkdir -p "${DMG_STAGE}"
    cp -R "${APP_BUNDLE}" "${DMG_STAGE}/"
    ln -s /Applications "${DMG_STAGE}/Applications"

    DMG_CREATED=0
    for attempt in 1 2 3 4; do
        rm -f "${DIST_DIR}/${DMG_NAME}"
        if diskutil image create from --help >/dev/null 2>&1; then
            if diskutil image create from --volumeName "${APP_NAME} ${APP_VERSION}" \
                --format UDZO \
                "${DMG_STAGE}" \
                "${DIST_DIR}/${DMG_NAME}"; then
                DMG_CREATED=1
                break
            fi
        fi
        if hdiutil create -volname "${APP_NAME} ${APP_VERSION}" \
            -srcfolder "${DMG_STAGE}" \
            -ov -format UDZO \
            "${DIST_DIR}/${DMG_NAME}"; then
            DMG_CREATED=1
            break
        fi
        echo "DMG creation attempt ${attempt} failed, retrying in 3s..."
        sleep 3
    done
    rm -rf "${DMG_STAGE}"

    if [ "${DMG_CREATED}" != "1" ]; then
        echo "Error: failed to create ${DMG_NAME} after 4 attempts" >&2
        exit 1
    fi

    (cd "${DIST_DIR}" && shasum -a 256 "${ZIP_NAME}" "${DMG_NAME}" > SHA256SUMS.txt)
    echo "=== Release artifacts ready in ${DIST_DIR} ==="
    ls -lh "${DIST_DIR}"
fi
