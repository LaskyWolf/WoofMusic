#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
WORKING_LOCATION="$(pwd)"

# FFmpegKit and MPVKit both ship ffmpeg libraries whose framework names differ
# only by case (Libavcodec.framework vs libavcodec.framework). The iOS installer
# (and isideload's re-signing pipeline, which extracts the IPA onto a
# case-INSENSITIVE Mac volume) merges those two folders, corrupting the FFmpegKit
# framework and producing "missing its bundle executable" at install time
#
# Fix: rename FFmpegKit's 7 colliding frameworks to an `fk_` prefix so they stay
# distinct from MPVKit's `Lib*` frameworks even on a case-insensitive filesystem.
# This renames the xcframework folder, the inner framework, the binary, the
# Info.plist CFBundleExecutable, and every cross install-name reference
rename_ffmpegkit_frameworks() {
    local xcf="$FFMPEG_KIT_XCF"
    local prefix="fk_"
    local libs=(libavcodec libavdevice libavfilter libavformat libavutil libswresample libswscale)
    local l
    for l in "${libs[@]}"; do
        rename_ffmpegkit_xcframework "$xcf" "$l" "${prefix}${l}"
    done
    relink_ffmpegkit_binaries "$xcf" "$prefix" "${libs[@]}"
    echo "Renamed ffmpeg-kit frameworks with '${prefix}' prefix."
}

# Renames one ffmpeg library's xcframework and every framework inside it.
rename_ffmpegkit_xcframework() {
    local xcf="$1" l="$2" new="$3"
    [ -d "$xcf/$l.xcframework" ] || return 0
    local xcnew="$xcf/$new.xcframework"
    mv "$xcf/$l.xcframework" "$xcnew"
    # Keep the xcframework manifest in sync with the renamed inner framework
    # Note: $new.framework contains $l.framework as a substring, so we must
    # patch LibraryPath (.../l.framework) before BinaryPath (.../l.framework/l)
    # and use a trailing-slash pattern for the binary name to avoid re-matching
    if [ -f "$xcnew/Info.plist" ]; then
        sed -i '' -e "s#$l\.framework#$new.framework#g" -e "s#/$l#/$new#g" "$xcnew/Info.plist"
    fi
    find "$xcnew" -type d -name "$l.framework" | while read -r fw; do
        rename_ffmpegkit_framework "$fw" "$l" "$new"
    done
}

# Renames one framework folder, its binary, bundle executable and install name.
rename_ffmpegkit_framework() {
    local fw="$1" l="$2" new="$3"
    local renamed
    renamed="$(dirname "$fw")/$new.framework"
    mv "$fw" "$renamed"
    [ -f "$renamed/$l" ] || return 0
    mv "$renamed/$l" "$renamed/$new"
    /usr/libexec/PlistBuddy -c "Set :CFBundleExecutable $new" "$renamed/Info.plist" 2>/dev/null || true
    chmod +w "$renamed/$new"
    install_name_tool -id "@rpath/$new.framework/$new" "$renamed/$new" 2>/dev/null || true
}

# Rewrites cross-references across every ffmpeg-kit Mach-O binary.
relink_ffmpegkit_binaries() {
    local xcf="$1" prefix="$2"
    shift 2
    local b old
    while IFS= read -r -d '' b; do
        file "$b" 2>/dev/null | grep -q "Mach-O" || continue
        chmod +w "$b"
        for old in "$@"; do
            install_name_tool -change "@rpath/$old.framework/$old" "@rpath/$prefix$old.framework/$prefix$old" "$b" 2>/dev/null || true
        done
    done < <(find "$xcf" -type f -path "*.framework/*" \( -name "fk_*" -o -name "ffmpegkit" \) -print0)
}
# Remove any stray extra Mach-O binary inside a framework (e.g. a leftover
# capitalized duplicate such as Ffmpegkit next to ffmpegkit). iOS/isideload expect
# exactly one executable per framework matching CFBundleExecutable
sanitize_framework_binaries() {
    local app="$1"
    local fwdir="$app/Frameworks"
    [ -d "$fwdir" ] || return 0
    for fw in "$fwdir"/*.framework; do
        [ -d "$fw" ] || continue
        local exe
        exe="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$fw/Info.plist" 2>/dev/null)"
        [ -n "$exe" ] || continue
        remove_stray_binaries "$fw" "$exe"
    done
}

# Removes every Mach-O file in the framework except its executable.
remove_stray_binaries() {
    local fw="$1" exe="$2"
    for f in "$fw"/*; do
        [ -f "$f" ] || continue
        [ "$(basename "$f")" = "$exe" ] && continue
        if file "$f" 2>/dev/null | grep -q "Mach-O"; then
            echo "Removing stray binary $(basename "$f") from $(basename "$fw")"
            rm -f "$f"
        fi
    done
}

# Adds or updates a string key in a plist (never fails the build).
inject_plist_string() {
    local key="$1" value="$2" plist="$3"
    /usr/libexec/PlistBuddy -c "Add :$key string $value" "$plist" 2>/dev/null \
        || /usr/libexec/PlistBuddy -c "Set :$key string $value" "$plist" 2>/dev/null || true
}

APPLICATION_NAME=Music
PROJECT_NAME=Trop
# MPVKit and FFmpegKit both ship ffmpeg libraries whose framework names differ
# only by case (Libavcodec.framework vs libavcodec.framework). On the default
# case-INSENSITIVE macOS volume those collapse into one directory and the wrong
# binary wins the merge, breaking the link. Build derived data on a case-SENSITIVE
# volume so the two framework sets stay distinct
CASE_SENSITIVE_VOL="$HOME/Library/Caches/TropBuild.sparseimage"
CASE_SENSITIVE_MOUNT="/Volumes/TropBuild"
if [ ! -f "$CASE_SENSITIVE_VOL" ]; then
    echo "Creating case-sensitive build volume at $CASE_SENSITIVE_VOL..."
    hdiutil create -size 20g -type SPARSE -fs 'Case-sensitive APFS' -volname TropBuild "$CASE_SENSITIVE_VOL"
fi
if ! mount | grep -q " $CASE_SENSITIVE_MOUNT "; then
    hdiutil attach "$CASE_SENSITIVE_VOL" -mountpoint "$CASE_SENSITIVE_MOUNT" -nobrowse >/dev/null 2>&1 \
        || { echo "ERROR: failed to mount case-sensitive build volume"; exit 1; }
fi

BUILD_DIR="$WORKING_LOCATION/build"
DERIVED_DATA_PATH="$CASE_SENSITIVE_MOUNT/DerivedDataApp"
# Assemble the .app and IPA on the case-sensitive volume so the distinct
# libavcodec.framework (FFmpegKit) and Libavcodec.framework (MPVKit) directories
# never collapse into one, and so the capitalized installer copies stay separate
STAGE_DIR="$CASE_SENSITIVE_MOUNT/stage"
OUTPUT_APP_PATH="$STAGE_DIR/$APPLICATION_NAME.app"
PAYLOAD_DIR="$STAGE_DIR/Payload"
# Named after the app version, e.g. WoofMusic-1.4.0.ipa.
MARKETING_VERSION="${MARKETING_VERSION:-$(sed -n 's/.*MARKETING_VERSION = \(.*\);/\1/p' "$WORKING_LOCATION/Trop.xcodeproj/project.pbxproj" | head -1)}"
IPA_PATH="$BUILD_DIR/WoofMusic-$MARKETING_VERSION.ipa"
FFMPEG_KIT_DIR="$BUILD_DIR/ffmpeg-kit-next"
FFMPEG_KIT_XCF="$BUILD_DIR/ffmpeg-kit-xcframeworks"
# v8.1.x tags are Nix-only (no ios.sh). v9.0.0+ ships the classic ios.sh entrypoint.
FFMPEG_KIT_TAG="${FFMPEG_KIT_TAG:-v9.0.0}"

mkdir -p "$BUILD_DIR"
mkdir -p "$STAGE_DIR"

if [ ! -d "$FFMPEG_KIT_XCF" ]; then
    echo "Building ffmpeg-kit-next ($FFMPEG_KIT_TAG)..."
    if [ ! -d "$FFMPEG_KIT_DIR" ]; then
        echo "    Cloning ffmpeg-kit-next..."
        git clone --depth 1 --branch "$FFMPEG_KIT_TAG" \
            https://github.com/arthenica/ffmpeg-kit-next.git "$FFMPEG_KIT_DIR"
    fi
    cd "$FFMPEG_KIT_DIR"
    if [ ! -f ./ios.sh ]; then
        echo "    ERROR: ios.sh missing in ffmpeg-kit-next @$FFMPEG_KIT_TAG"
        echo "    Use a tag that includes the classic build scripts (v9.0.0+), or nix-ios.sh."
        exit 1
    fi
    if ! command -v gsed >/dev/null 2>&1; then
        echo "    Installing build dependencies..."
        brew install gnu-sed pkg-config autoconf automake libtool
    fi
    # One -x invocation builds device + simulator into a single XCFramework.
    # Separate ios.sh runs recreate the output directory and drop the earlier
    # slice, which breaks device IPA linking. Disable unused default arches.
    echo "Building arm64 device + simulator XCFrameworks..."
    SED=gsed ./ios.sh -x --spm --enable-lib-openssl \
        --disable-arch-arm64e \
        --disable-arch-arm64-mac-catalyst \
        --disable-arch-x86-64 \
        --disable-arch-x86-64-mac-catalyst \
        || { echo "    FAILED: ffmpeg-kit XCFramework build"; exit 1; }
    echo "Copying xcframeworks..."
    cp -R "$FFMPEG_KIT_DIR/prebuilt/bundle-apple-xcframework-ios-12.1" "$FFMPEG_KIT_XCF"
    echo "ffmpeg-kit-next build complete."
    cd "$WORKING_LOCATION"
fi

# Safety net: if the renamed ffmpeg-kit framework binary is missing, restore the
# pristine prebuilt bundle (lowercase) without rebuilding
if [ ! -f "$FFMPEG_KIT_XCF/fk_libavcodec.xcframework/ios-arm64/fk_libavcodec.framework/fk_libavcodec" ] \
   && [ -d "$FFMPEG_KIT_DIR/prebuilt/bundle-apple-xcframework-ios-12.1" ]; then
    echo "Restoring pristine ffmpeg-kit xcframeworks from prebuilt..."
    rm -rf "$FFMPEG_KIT_XCF"
    cp -R "$FFMPEG_KIT_DIR/prebuilt/bundle-apple-xcframework-ios-12.1" "$FFMPEG_KIT_XCF"
fi

# Rename FFmpegKit frameworks away from MPVKit's case-only-different names
# Idempotent: only runs while the pristine lowercase xcframeworks are present
if [ -d "$FFMPEG_KIT_XCF/libavcodec.xcframework" ]; then
    rename_ffmpegkit_frameworks
fi

cd "$BUILD_DIR"

XCODEBUILD_ACTION="${XCODEBUILD_ACTION:-build}"
if [ "${CLEAN_BUILD:-0}" = "1" ]; then
    XCODEBUILD_ACTION="clean build"
fi

# Inject Last.fm secrets from GH Secrets -> Info.plist
# Trim whitespace/newlines (secrets pasted with newline cause error 6)
# Only required for CI (GitHub Actions) builds. Local builds are exempt:
# without LASTFM_API_KEY/LASTFM_SECRET the app just runs with Last.fm
# features unconfigured, so skip injection entirely instead of warning.
# If a local build DOES export the keys manually, they are still injected.
LASTFM_API_KEY_TRIMMED="$(echo "${LASTFM_API_KEY:-}" | tr -d '\r\n' | xargs 2>/dev/null || echo "${LASTFM_API_KEY:-}")"
LASTFM_SECRET_TRIMMED="$(echo "${LASTFM_SECRET:-}" | tr -d '\r\n' | xargs 2>/dev/null || echo "${LASTFM_SECRET:-}")"

if [ "${GITHUB_ACTIONS:-}" = "true" ] || [ -n "$LASTFM_API_KEY_TRIMMED" ] || [ -n "$LASTFM_SECRET_TRIMMED" ]; then

    if [ -n "$LASTFM_API_KEY_TRIMMED" ]; then
        echo "Injecting LASTFM_API_KEY (len=${#LASTFM_API_KEY_TRIMMED})"
        inject_plist_string "LASTFM_API_KEY" "$LASTFM_API_KEY_TRIMMED" "$WORKING_LOCATION/Trop/Resources/Info.plist"
    else
        echo "Warning: LASTFM_API_KEY empty - Last.fm login will fail with error 6"
    fi
    if [ -n "$LASTFM_SECRET_TRIMMED" ]; then
        echo "Injecting LASTFM_SECRET (len=${#LASTFM_SECRET_TRIMMED})"
        inject_plist_string "LASTFM_SECRET" "$LASTFM_SECRET_TRIMMED" "$WORKING_LOCATION/Trop/Resources/Info.plist"
    else
        echo "Warning: LASTFM_SECRET empty - Last.fm login will fail with error 6"
    fi
    XCODE_LASTFM_ARGS=()
    if [ -n "$LASTFM_API_KEY_TRIMMED" ]; then
        XCODE_LASTFM_ARGS+=("INFOPLIST_KEY_LASTFM_API_KEY=$LASTFM_API_KEY_TRIMMED")
    fi
    if [ -n "$LASTFM_SECRET_TRIMMED" ]; then
        XCODE_LASTFM_ARGS+=("INFOPLIST_KEY_LASTFM_SECRET=$LASTFM_SECRET_TRIMMED")
    fi

else
    echo "Local build: LASTFM_API_KEY / LASTFM_SECRET not provided - skipping Last.fm credential injection."
fi

# Discord Social SDK: proprietary xcframework, not in the repo. When it was
# downloaded to build/discord (see the workflow), link and embed it; otherwise
# the Discord bridge compiles as a stub and Discord login reports an error.
DISCORD_SDK_XCF="$WORKING_LOCATION/build/discord/discord_partner_sdk.xcframework"
DISCORD_SDK_SLICE="$DISCORD_SDK_XCF/ios-arm64"
XCODE_DISCORD_ARGS=()
if [ -d "$DISCORD_SDK_SLICE/discord_partner_sdk.framework" ]; then
    echo "Discord Social SDK found - linking it."
    XCODE_DISCORD_ARGS+=(
        "FRAMEWORK_SEARCH_PATHS=\$(inherited) $DISCORD_SDK_SLICE"
        "HEADER_SEARCH_PATHS=\$(inherited) $DISCORD_SDK_SLICE/discord_partner_sdk.framework/Headers"
        "OTHER_LDFLAGS=\$(inherited) -framework discord_partner_sdk"
    )
else
    echo "Discord Social SDK not found - Discord presence stays disabled."
fi

# CI sets CURRENT_PROJECT_VERSION to the run number
# so AltStore/Feather can detect nightly updates while marketing version stays put.
XCODE_VERSION_ARGS=()
if [ -n "${CURRENT_PROJECT_VERSION:-}" ]; then
    XCODE_VERSION_ARGS+=("CURRENT_PROJECT_VERSION=$CURRENT_PROJECT_VERSION")
fi
if [ -n "${MARKETING_VERSION:-}" ]; then
    XCODE_VERSION_ARGS+=("MARKETING_VERSION=$MARKETING_VERSION")
fi

# RUN_APP_TESTS=1 runs the TropAppTests target on an iPhone simulator instead of
# building the IPA. The Discord SDK is left out: its args point at the device slice.
if [ "${RUN_APP_TESTS:-0}" = "1" ]; then
    # An iPhone from the newest iOS runtime: older runtimes may not work with this Xcode.
    SIMULATOR_ID="$(xcrun simctl list devices available iPhone -j | python3 -c '
import json, re, sys
devices = json.load(sys.stdin)["devices"]
runtimes = [r for r in devices if "iOS" in r and devices[r]]
newest = max(runtimes, key=lambda r: [int(n) for n in re.findall(r"[0-9]+", r.split("iOS")[-1])])
print(devices[newest][0]["udid"])')"
    echo "Testing on simulator $SIMULATOR_ID"
    RESULT_BUNDLE="$DERIVED_DATA_PATH/AppTests.xcresult"
    rm -rf "$RESULT_BUNDLE"
    if ! xcodebuild -project "$WORKING_LOCATION/$PROJECT_NAME.xcodeproj" \
        -scheme "$PROJECT_NAME" \
        -configuration Debug \
        -derivedDataPath "$DERIVED_DATA_PATH" \
        -destination "id=$SIMULATOR_ID" \
        -resultBundlePath "$RESULT_BUNDLE" \
        test \
        SKIP_SWIFTLINT=YES CODE_SIGNING_ALLOWED=NO; then
        # xcodebuild's log names failing tests but not why: print each failure's messages.
        xcrun xcresulttool get test-results tests --path "$RESULT_BUNDLE" | python3 "$WORKING_LOCATION/scripts/print_test_failures.py"
        exit 1
    fi
    exit
fi

# shellcheck disable=SC2086
# Empty arrays + `set -u` explode on macOS bash 3.2; expand only when populated.
xcodebuild -project "$WORKING_LOCATION/$PROJECT_NAME.xcodeproj" \
    -scheme "$PROJECT_NAME" \
    -configuration Release \
    -derivedDataPath "$DERIVED_DATA_PATH" \
    -destination 'generic/platform=iOS' \
    $XCODEBUILD_ACTION \
    SKIP_SWIFTLINT=YES \
    CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGN_ENTITLEMENTS="" CODE_SIGNING_ALLOWED="NO" \
    ${XCODE_LASTFM_ARGS[@]+"${XCODE_LASTFM_ARGS[@]}"} \
    ${XCODE_DISCORD_ARGS[@]+"${XCODE_DISCORD_ARGS[@]}"} \
    ${XCODE_VERSION_ARGS[@]+"${XCODE_VERSION_ARGS[@]}"}

DD_APP_PATH="$DERIVED_DATA_PATH/Build/Products/Release-iphoneos/$APPLICATION_NAME.app"

if [ ! -d "$DD_APP_PATH" ]; then
    echo "Error: built app not found at $DD_APP_PATH"
    exit 1
fi

rm -rf "$OUTPUT_APP_PATH"
cp -r "$DD_APP_PATH" "$OUTPUT_APP_PATH"

if [ ${#XCODE_DISCORD_ARGS[@]} -gt 0 ]; then
    mkdir -p "$OUTPUT_APP_PATH/Frameworks"
    rm -rf "$OUTPUT_APP_PATH/Frameworks/discord_partner_sdk.framework"
    cp -R "$DISCORD_SDK_SLICE/discord_partner_sdk.framework" "$OUTPUT_APP_PATH/Frameworks/"
fi

# Strip any leftover duplicate/extra Mach-O binaries from embedded frameworks
sanitize_framework_binaries "$OUTPUT_APP_PATH"

codesign --remove "$OUTPUT_APP_PATH" || true
rm -rf "$OUTPUT_APP_PATH/_CodeSignature"
rm -rf "$OUTPUT_APP_PATH/embedded.mobileprovision"

rm -rf "$PAYLOAD_DIR"
mkdir -p "$PAYLOAD_DIR"
cp -r "$OUTPUT_APP_PATH" "$PAYLOAD_DIR/$APPLICATION_NAME.app"

if [ -f "$PAYLOAD_DIR/$APPLICATION_NAME.app/$APPLICATION_NAME" ]; then
    strip "$PAYLOAD_DIR/$APPLICATION_NAME.app/$APPLICATION_NAME"
fi

# Ad-hoc sign with the entitlements files, after strip (strip breaks a signature).
# Sideloading tools read the App Group from this signature and register it,
# so the widgets can read what the app writes. A failure only loses that.
sign_with_entitlements() {
    local app="$PAYLOAD_DIR/$APPLICATION_NAME.app"
    local widget="$app/PlugIns/WoofWidgets.appex"
    local share="$app/PlugIns/WoofShare.appex"
    find "$app/Frameworks" -maxdepth 1 \( -name "*.framework" -o -name "*.dylib" \) \
        -exec codesign -f -s - {} \; 2>/dev/null || true
    if [ -d "$widget" ]; then
        codesign -f -s - --entitlements "$WORKING_LOCATION/WoofWidgets/WoofWidgets.entitlements" "$widget" || return 1
    fi
    if [ -d "$share" ]; then
        codesign -f -s - "$share" || return 1
    fi
    codesign -f -s - --entitlements "$WORKING_LOCATION/Trop/Trop.entitlements" "$app"
}
if ! sign_with_entitlements; then
    echo "Warning: ad-hoc signing failed; widgets will show their placeholder after sideloading."
fi

cd "$STAGE_DIR"
rm -f "$IPA_PATH"
zip -qr "$IPA_PATH" "Payload"

rm -rf "$PAYLOAD_DIR"

echo "IPA created at $IPA_PATH"
