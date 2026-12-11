#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# release_ios.sh — version-number regression test (no build, no network, ~1s)
# ==============================================================================
# Why this file exists
# ---------------------
# `--build-number` used to reach nothing but an echo statement. The script read the number it
# would print, then archived whatever CURRENT_PROJECT_VERSION happened to be in the generated
# Xcode project. So `./release_ios.sh --upload --build-number 21` would print
# "uploading build 21" and upload build 20 — the exact number App Store Connect dedupes on, whose
# rejection (ITMS-4238 "Redundant Binary Upload") never mentions version overrides.
#
# The same block also *adopted* the build number from the exported pbxproj, so a stale
# Godot/build/ios/ left over from an older run silently decided what the release claimed to be:
# observed 2026-09-20, --dry-run printed "build 1" while export_presets.cfg said 20.
#
# Both failures are invisible to every other suite in this repo: they are not Godot code, they
# need no rendering, and they only show up as a wrong number in a log line or a rejected upload
# minutes later. Hence a plain shell test, asserting on the decision rather than on a build.
#
# What it checks
# --------------
#   1. --build-number <n> wins, and is reported as n.
#   2. With no flag, the number comes from export_presets.cfg (never from a stale export).
#   3. The archive command actually carries both values as xcodebuild build-setting overrides —
#      i.e. the number is *applied*, not merely printed.
#   4. The build number is never reassigned from the exported pbxproj.
#   5. Invalid / valueless --build-number values fail loudly instead of silently falling back.
#
# --dry-run is used throughout because it prints the resolved numbers and runs no build; it also
# continues past preflight failures by design, so this test does not require an Apple Distribution
# certificate, a signed-in App Store Connect account, or a configured machine.

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RELEASE_SCRIPT="$REPO_DIR/release_ios.sh"
PRESET="$REPO_DIR/Godot/export_presets.cfg"

PASS=0
FAIL=0
ok()   { echo "  ✓ $1"; PASS=$((PASS + 1)); }
bad()  { echo "  ✗ $1"; FAIL=$((FAIL + 1)); }

echo "== release_ios.sh version-number regression =="

[ -f "$RELEASE_SCRIPT" ] || { echo "  ✗ missing $RELEASE_SCRIPT"; exit 1; }
[ -f "$PRESET" ]         || { echo "  ✗ missing $PRESET"; exit 1; }

PRESET_BUILD="$(grep -m1 'application/version' "$PRESET" | cut -d'"' -f2)"
PRESET_SHORT="$(grep -m1 'application/short_version' "$PRESET" | cut -d'"' -f2)"
PROJECT_GODOT="$REPO_DIR/Godot/project.godot"
[ -f "$PROJECT_GODOT" ] || { echo "  ✗ missing $PROJECT_GODOT"; exit 1; }
PROJECT_VER="$(grep -m1 '^config/version=' "$PROJECT_GODOT" | cut -d'"' -f2)"
PROJECT_BUILD="$(grep -m1 '^build_number=' "$PROJECT_GODOT" | cut -d'"' -f2)"
[ "$PROJECT_VER" = "$PRESET_SHORT" ] && ok "project.godot config/version ($PROJECT_VER) matches export_presets.cfg ($PRESET_SHORT)" \
                                     || bad "project.godot config/version '$PROJECT_VER' != export_presets.cfg '$PRESET_SHORT'"
[ "$PROJECT_BUILD" = "$PRESET_BUILD" ] && ok "project.godot build_number ($PROJECT_BUILD) matches export_presets.cfg ($PRESET_BUILD)" \
                                       || bad "project.godot build_number '$PROJECT_BUILD' != export_presets.cfg '$PRESET_BUILD'"

# --- 1 & 2: what number does a run report? -----------------------------------
reported_build() {   # reported_build [--build-number N]
    "$RELEASE_SCRIPT" --dry-run "$@" 2>&1 \
        | sed -n 's/.*Marketing version [^,]*, build \([0-9]*\).*/\1/p' | head -1
}

GOT="$(reported_build --build-number 21)"
[ "$GOT" = "21" ] && ok "--build-number 21 is reported as 21" \
                  || bad "--build-number 21 reported '$GOT' (expected 21)"

GOT="$(reported_build)"
[ "$GOT" = "$PRESET_BUILD" ] && ok "no flag reports export_presets.cfg's $PRESET_BUILD" \
                             || bad "no flag reported '$GOT' (expected preset $PRESET_BUILD)"

# The stale-export trap: a leftover Godot/build/ios/ used to be able to override this. Assert the
# decision cannot come from there by checking the script never assigns BUILD_NUMBER from it.
if grep -qE 'BUILD_NUMBER="\$EXPORTED_BUILD"' "$RELEASE_SCRIPT"; then
    bad "BUILD_NUMBER is still adopted from the exported pbxproj (stale export can rename a release)"
else
    ok "BUILD_NUMBER is never taken from the exported pbxproj"
fi

# --- 3: is the number actually applied to the build? -------------------------
# The archive line is where it has to appear; a number that only reaches echo is the original bug.
ARCHIVE_CMD="$(sed -n '/^run xcodebuild -project/,/^    archive$/p' "$RELEASE_SCRIPT")"
if printf '%s' "$ARCHIVE_CMD" | grep -q 'CURRENT_PROJECT_VERSION="\$BUILD_NUMBER"'; then
    ok "archive passes CURRENT_PROJECT_VERSION=\$BUILD_NUMBER (the number reaches the artifact)"
else
    bad "archive does not pass CURRENT_PROJECT_VERSION — --build-number would be inert again"
fi
if printf '%s' "$ARCHIVE_CMD" | grep -q 'MARKETING_VERSION="\$SHORT_VERSION"'; then
    ok "archive passes MARKETING_VERSION=\$SHORT_VERSION"
else
    bad "archive does not pass MARKETING_VERSION"
fi

# Both overrides are only meaningful because the template resolves its plist keys to them. If a
# future template inlines literals instead, these arguments become decorative and this whole
# mechanism silently stops working -- so assert the indirection the overrides rely on.
# Note the plist puts each key and its value on separate lines, so this reads the value line that
# follows the key rather than trying to match both on one line (the first version of this check
# did exactly that and "passed" by skipping, which is the failure mode it was written to catch).
TEMPLATE_PLIST="$(mktemp)"
if unzip -p "$HOME/Library/Application Support/Godot/export_templates"/4.*.stable/ios.zip \
        'godot_apple_embedded/godot_apple_embedded-Info.plist' > "$TEMPLATE_PLIST" 2>/dev/null \
        && [ -s "$TEMPLATE_PLIST" ]; then
    if grep -A1 '<key>CFBundleVersion</key>' "$TEMPLATE_PLIST" \
            | grep -q 'CURRENT_PROJECT_VERSION'; then
        ok "iOS template resolves CFBundleVersion to \$(CURRENT_PROJECT_VERSION)"
    else
        bad "template's CFBundleVersion is not \$(CURRENT_PROJECT_VERSION) — the override is inert"
    fi
    if grep -A1 '<key>CFBundleShortVersionString</key>' "$TEMPLATE_PLIST" \
            | grep -q 'MARKETING_VERSION'; then
        ok "iOS template resolves CFBundleShortVersionString to \$(MARKETING_VERSION)"
    else
        bad "template's CFBundleShortVersionString is not \$(MARKETING_VERSION)"
    fi
else
    echo "  – template not found; skipped (install iOS export templates to run this check)"
fi
rm -f "$TEMPLATE_PLIST"

# --- 4: the archive is verified, not assumed --------------------------------
if grep -q 'plutil -extract CFBundleVersion raw "\$ARCHIVED_PLIST"' "$RELEASE_SCRIPT"; then
    ok "archive's own Info.plist is checked after the build"
else
    bad "no post-archive CFBundleVersion check — a silently-ignored override would go unnoticed"
fi

# --- 5: bad input fails loudly ----------------------------------------------
expect_fail() {   # expect_fail <label> <args...>
    local label="$1"; shift
    if "$RELEASE_SCRIPT" --dry-run "$@" >/dev/null 2>&1; then
        bad "$label was accepted (expected a non-zero exit)"
    else
        ok "$label is rejected"
    fi
}
expect_fail "--build-number abc" abc
expect_fail "--build-number (no value)" ""
expect_fail "--build-number -1" -1

# --- 6: the export/re-sign step, and which artifact the signing checks read -----
# Distribution signing moved out of the archive and into -exportArchive, so the file that decides
# whether an upload works is now the .ipa. These assert the checks followed it there, that the
# archive no longer hard-fails on the development profile it is expected to carry (that conflict
# made a route-B archive impossible: measured 2026-09-21), and that a plain run cannot upload.
if grep -qF 'xcodebuild -exportArchive' "$RELEASE_SCRIPT"; then
    ok "an -exportArchive step exists (the .ipa is produced by the script)"
else
    bad "no -exportArchive step — nothing re-signs the archive for distribution"
fi

if grep -qF '<key>method</key><string>app-store-connect</string>' "$RELEASE_SCRIPT"; then
    ok "export uses method=app-store-connect"
else
    bad "export does not use app-store-connect (Xcode 15 rejects the old 'app-store' value)"
fi

# The regression that motivated route B: a development-signed archive is the *expected* input here.
if grep -qF 'The archive is signed with a DEVELOPMENT profile' "$RELEASE_SCRIPT"; then
    bad "the archive still hard-fails on a development profile — distribution signing could never run"
else
    ok "the archive no longer fails on a development profile (distribution is checked on the .ipa)"
fi

if grep -qF 'ProvisionedDevices raw "$IPA_PROFILE_PLIST"' "$RELEASE_SCRIPT"; then
    ok "the .ipa's embedded profile is checked for a device list"
else
    bad "the .ipa's profile is not checked for ProvisionedDevices — a dev-signed upload could slip through"
fi

if grep -qF 'get-task-allow' "$RELEASE_SCRIPT" && grep -qF 'IPA_GTA' "$RELEASE_SCRIPT"; then
    ok "the .ipa is checked for get-task-allow (a debuggable build must not upload)"
else
    bad "get-task-allow is not checked on the .ipa"
fi

if grep -qF '*Distribution*)' "$RELEASE_SCRIPT"; then
    ok "the .ipa's signing Authority must be a Distribution certificate"
else
    bad "the .ipa's signing Authority is not verified to be a Distribution one"
fi

if grep -qF 'beta-reports-active' "$RELEASE_SCRIPT"; then
    ok "the TestFlight entitlement (beta-reports-active) is reported"
else
    bad "beta-reports-active is not checked — a build TestFlight refuses would look fine"
fi

# A plain `./release_ios.sh` must never reach Apple. The verify-only export is the one that passes
# an empty destination; destination=upload must belong solely to the --upload path.
if grep -qF 'write_export_options "$EXPORT_OPTIONS" ""' "$RELEASE_SCRIPT"; then
    ok "the verify-only export sets no destination (a plain run uploads nothing)"
else
    bad "the non-upload export may be setting destination=upload — a plain run could upload"
fi

if grep -qF 'write_export_options "$EXPORT_OPTIONS" "upload"' "$RELEASE_SCRIPT"; then
    ok "--upload is the only path that sets destination=upload"
else
    bad "no upload path found — --upload would export without uploading"
fi

# --- 7: iOS native bridge canonical extraction, idempotency & SDK typecheck ---
DEPLOY_SCRIPT="$REPO_DIR/deploy_ios.sh"
BRIDGE_SWIFT="$REPO_DIR/scripts/ios_native_bridge.swift"
AUTH_GD="$REPO_DIR/Godot/scripts/auth_service.gd"

if [ -f "$BRIDGE_SWIFT" ]; then
    ok "canonical scripts/ios_native_bridge.swift exists"
else
    bad "missing scripts/ios_native_bridge.swift"
fi

for sc_label in "release_ios.sh:$RELEASE_SCRIPT" "deploy_ios.sh:$DEPLOY_SCRIPT"; do
    sc_name="${sc_label%%:*}"
    sc_path="${sc_label#*:}"
    if grep -qF 'ios_native_bridge.swift' "$sc_path"; then
        ok "$sc_name references scripts/ios_native_bridge.swift"
    else
        bad "$sc_name does not reference scripts/ios_native_bridge.swift"
    fi
    if grep -qF 'class AppleAuthBridge' "$sc_path"; then
        bad "$sc_name still duplicates inline class AppleAuthBridge"
    else
        ok "$sc_name has no duplicated inline class AppleAuthBridge"
    fi
    if grep -qF 'BEGIN SPIRITBOUND_NATIVE_BRIDGE' "$sc_path" && grep -qF 'END SPIRITBOUND_NATIVE_BRIDGE' "$sc_path"; then
        ok "$sc_name injects via BEGIN/END SPIRITBOUND_NATIVE_BRIDGE markers"
    else
        bad "$sc_name is missing BEGIN/END SPIRITBOUND_NATIVE_BRIDGE markers"
    fi
done

# Temp-file idempotency test for marker injection & legacy migration
if [ -f "$BRIDGE_SWIFT" ]; then
    TMP_DUMMY="$(mktemp)"
    printf '// Godot generated dummy.swift\n' > "$TMP_DUMMY"
    python3 - "$TMP_DUMMY" "$BRIDGE_SWIFT" << 'PYEOF'
import sys
dummy_path, bridge_path = sys.argv[1], sys.argv[2]
BEGIN = "// BEGIN SPIRITBOUND_NATIVE_BRIDGE"
END = "// END SPIRITBOUND_NATIVE_BRIDGE"

def inject(path, bpath):
    with open(path, "r", encoding="utf-8") as f:
        src = f.read()
    with open(bpath, "r", encoding="utf-8") as f:
        bridge = f.read().rstrip()
    marked = f"{BEGIN}\n{bridge}\n{END}\n"
    if BEGIN in src and END in src:
        start_idx = src.index(BEGIN)
        end_idx = src.index(END, start_idx) + len(END)
        if end_idx < len(src) and src[end_idx] == "\n":
            end_idx += 1
        out = src[:start_idx] + marked + src[end_idx:]
    elif "AppleAuthBridge" in src:
        cut_idx = -1
        for needle in ("\nimport Foundation\nimport UIKit", "import Foundation\nimport UIKit", "@objc public class TapticBridge"):
            idx = src.find(needle)
            if idx != -1:
                cut_idx = idx
                break
        prefix = src[:cut_idx].rstrip() if cut_idx != -1 else src.rstrip()
        out = (prefix + "\n\n" if prefix else "") + marked
    else:
        prefix = src.rstrip()
        out = (prefix + "\n\n" if prefix else "") + marked
    with open(path, "w", encoding="utf-8") as f:
        f.write(out)

# 1. Fresh injection + repeated injection must be idempotent
inject(dummy_path, bridge_path)
inject(dummy_path, bridge_path)
with open(dummy_path, "r", encoding="utf-8") as f:
    res = f.read()
assert res.count(BEGIN) == 1, f"expected 1 BEGIN marker, got {res.count(BEGIN)}"
assert res.count(END) == 1, f"expected 1 END marker, got {res.count(END)}"
assert res.count("class AppleAuthBridge") == 1, f"expected 1 AppleAuthBridge, got {res.count('class AppleAuthBridge')}"

# 2. Legacy markerless dummy.swift must migrate cleanly with no duplication
with open(dummy_path, "w", encoding="utf-8") as f:
    f.write("// dummy header\n\nimport Foundation\nimport UIKit\npublic class AppleAuthBridge {}\n")
inject(dummy_path, bridge_path)
with open(dummy_path, "r", encoding="utf-8") as f:
    migrated = f.read()
assert migrated.count(BEGIN) == 1, f"expected 1 BEGIN after migration, got {migrated.count(BEGIN)}"
assert migrated.count("class AppleAuthBridge") == 1, f"expected 1 AppleAuthBridge after migration, got {migrated.count('class AppleAuthBridge')}"
assert "// dummy header" in migrated, "lost dummy header during migration"
PYEOF
    if [ $? -eq 0 ]; then
        ok "bridge marker injection is idempotent and migrates legacy markerless dummy.swift"
    else
        bad "bridge marker injection idempotency/migration check failed"
    fi
    rm -f "$TMP_DUMMY"
fi

# Swift SDK typecheck (iPhoneOS SDK when available, swiftc -parse fallback otherwise)
if [ -f "$BRIDGE_SWIFT" ]; then
    if command -v xcrun >/dev/null 2>&1 && xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
        if xcrun --sdk iphoneos swiftc -typecheck -warnings-as-errors -target arm64-apple-ios14.0 "$BRIDGE_SWIFT"; then
            ok "scripts/ios_native_bridge.swift passes iPhoneOS SDK swiftc -typecheck (0 warnings)"
        else
            bad "scripts/ios_native_bridge.swift failed iPhoneOS SDK swiftc -typecheck"
        fi
    elif command -v swiftc >/dev/null 2>&1; then
        if swiftc -parse "$BRIDGE_SWIFT"; then
            ok "scripts/ios_native_bridge.swift passes swiftc -parse (iPhoneOS SDK unavailable)"
        else
            bad "scripts/ios_native_bridge.swift failed swiftc -parse"
        fi
    else
        echo "  – swiftc not installed; skipped Swift parse/typecheck"
    fi
fi

# Static invariants on scripts/ios_native_bridge.swift & Godot/scripts/auth_service.gd
if [ -f "$BRIDGE_SWIFT" ]; then
    grep -qF 'didFinishLaunchingNotification' "$BRIDGE_SWIFT" \
        && ok "bridge defers UIKit setup until didFinishLaunchingNotification" \
        || bad "bridge missing didFinishLaunchingNotification deferral"

    grep -qF 'activeController' "$BRIDGE_SWIFT" && grep -qF 'isSigningIn' "$BRIDGE_SWIFT" \
        && ok "AppleAuthBridge retains activeController and guards with isSigningIn" \
        || bad "AppleAuthBridge missing activeController or isSigningIn guard"

    grep -qF 'DispatchSourceTimer' "$BRIDGE_SWIFT" && grep -qF 'isRunning' "$BRIDGE_SWIFT" && ! grep -qF 'Thread.sleep' "$BRIDGE_SWIFT" \
        && ok "TriggerWatcher uses lifecycle-aware DispatchSourceTimer + isRunning (no Thread.sleep)" \
        || bad "TriggerWatcher missing DispatchSourceTimer/isRunning or still uses Thread.sleep"

    grep -qF 'swizzledOpenURLClasses' "$BRIDGE_SWIFT" && grep -qF 'swizzledSceneOpenURLClasses' "$BRIDGE_SWIFT" \
        && grep -qF 'class_replaceMethod' "$BRIDGE_SWIFT" && ! grep -qF 'method_exchangeImplementations' "$BRIDGE_SWIFT" \
        && ok "AppURLInterceptor uses per-selector swizzle tracking + class_replaceMethod (no method_exchangeImplementations)" \
        || bad "AppURLInterceptor swizzling invariants violated"

    grep -qF 'connectedScenes' "$BRIDGE_SWIFT" && grep -qF 'LaunchOptionsKey.url' "$BRIDGE_SWIFT" \
        && ! grep -qF 'UIApplication.shared.windows' "$BRIDGE_SWIFT" \
        && ok "bridge uses connectedScenes + LaunchOptionsKey.url (no deprecated UIApplication.shared.windows)" \
        || bad "bridge missing connectedScenes/LaunchOptionsKey.url or uses deprecated UIApplication.shared.windows"

    grep -qF 'isExcludedFromBackup' "$BRIDGE_SWIFT" && grep -qF 'completeFileProtection' "$BRIDGE_SWIFT" \
        && ok "bridge marks auth artifacts isExcludedFromBackup and completeFileProtection" \
        || bad "bridge missing isExcludedFromBackup or completeFileProtection"

    grep -qF 'willConnectTo' "$BRIDGE_SWIFT" && grep -qF 'connectionOptions.urlContexts' "$BRIDGE_SWIFT" \
        && ok "bridge swizzles scene(_:willConnectTo:options:) for cold-start URL contexts" \
        || bad "bridge missing scene(_:willConnectTo:options:) cold-start URL handling"

    grep -qF 'removeStaleAuthFiles' "$BRIDGE_SWIFT" && ! grep -qF 'saveResultToAll' "$BRIDGE_SWIFT" \
        && ok "bridge writes single-copy auth results and removes stale copies" \
        || bad "bridge still writes duplicate auth copies or missing stale cleanup"

    grep -qF 'import CryptoKit' "$BRIDGE_SWIFT" && grep -qF 'request.nonce' "$BRIDGE_SWIFT" \
        && ok "AppleAuthBridge imports CryptoKit and attaches SHA-256 request.nonce" \
        || bad "AppleAuthBridge missing CryptoKit import or request.nonce"

    grep -qF 'resetSignInState' "$BRIDGE_SWIFT" && grep -qF 'signInTimeoutWorkItem' "$BRIDGE_SWIFT" \
        && ok "AppleAuthBridge provides main-thread resetSignInState and signInTimeoutWorkItem timeout" \
        || bad "AppleAuthBridge missing resetSignInState or signInTimeoutWorkItem"

    grep -qF 'oauth_pkce_verifier.dat' "$BRIDGE_SWIFT" && grep -qF 'spiritbound-save.json' "$BRIDGE_SWIFT" \
        && ok "AppURLInterceptor.resolveUserDirectory probes Godot user:// files for cold-launch OAuth recovery" \
        || bad "AppURLInterceptor.resolveUserDirectory missing oauth_pkce_verifier.dat/spiritbound-save.json probe"

    ! grep -qF 'fatalError' "$BRIDGE_SWIFT" \
        && ok "scripts/ios_native_bridge.swift has zero fatalError calls" \
        || bad "scripts/ios_native_bridge.swift contains fatalError"
fi

# --- 8: CFBundleURLTypes plist injection regression (buggy grep guard must stay dead) ---
for sc_label in "release_ios.sh:$RELEASE_SCRIPT" "deploy_ios.sh:$DEPLOY_SCRIPT"; do
    sc_name="${sc_label%%:*}"
    sc_path="${sc_label#*:}"
    if grep -qE 'grep -q "spiritbound" "\$PLIST"' "$sc_path"; then
        bad "$sc_name still uses buggy grep -q \"spiritbound\" \"\$PLIST\" guard (falsely matches bundle ID)"
    else
        ok "$sc_name does not use buggy grep -q \"spiritbound\" \"\$PLIST\" guard"
    fi
    if grep -qF 'CFBundleURLTypes' "$sc_path" && grep -qF 'plistlib' "$sc_path"; then
        ok "$sc_name injects/checks CFBundleURLTypes authoritatively via plistlib"
    else
        bad "$sc_name missing authoritative plistlib CFBundleURLTypes injection"
    fi
done

if grep -qF 'ARCHIVED_PLIST' "$RELEASE_SCRIPT" && grep -qF "Archive Info.plist registers CFBundleURLTypes scheme 'spiritbound'" "$RELEASE_SCRIPT"; then
    ok "release_ios.sh verifies CFBundleURLTypes scheme 'spiritbound' on post-archive Info.plist"
else
    bad "release_ios.sh missing post-archive CFBundleURLTypes scheme check"
fi

TMP_PLIST="$(mktemp)"
python3 - "$TMP_PLIST" << 'PYEOF'
import plistlib, sys

plist_path = sys.argv[1]
# Seed a plist that ALREADY contains "spiritbound" via CFBundleIdentifier (the exact case that broke grep)
initial = {
    "CFBundleIdentifier": "com.jiacong.spiritbound",
    "CFBundleShortVersionString": "1.0.0",
    "CFBundleVersion": "1",
}
with open(plist_path, "wb") as f:
    plistlib.dump(initial, f)

def ensure_scheme(path):
    with open(path, "rb") as f:
        data = plistlib.load(f)
    url_types = data.get("CFBundleURLTypes")
    if not isinstance(url_types, list):
        url_types = []
    has_scheme = any(
        isinstance(e, dict) and isinstance(e.get("CFBundleURLSchemes"), list) and "spiritbound" in e["CFBundleURLSchemes"]
        for e in url_types
    )
    if not has_scheme:
        url_types.append({
            "CFBundleURLName": "com.jiacong.spiritbound",
            "CFBundleURLSchemes": ["spiritbound"],
        })
        data["CFBundleURLTypes"] = url_types
        with open(path, "wb") as f:
            plistlib.dump(data, f)

ensure_scheme(plist_path)
ensure_scheme(plist_path)  # idempotent check

with open(plist_path, "rb") as f:
    final_data = plistlib.load(f)

url_types = final_data.get("CFBundleURLTypes", [])
assert isinstance(url_types, list) and len(url_types) == 1, f"expected 1 CFBundleURLTypes entry, got {url_types}"
assert url_types[0]["CFBundleURLName"] == "com.jiacong.spiritbound"
assert url_types[0]["CFBundleURLSchemes"] == ["spiritbound"]
PYEOF
if [ $? -eq 0 ]; then
    ok "CFBundleURLTypes injection succeeds even when CFBundleIdentifier already contains 'spiritbound' (and is idempotent)"
else
    bad "CFBundleURLTypes plist injection regression check failed"
fi
rm -f "$TMP_PLIST"

if ! grep -qF 'spiritbound-internal' "$BRIDGE_SWIFT" "$RELEASE_SCRIPT" "$DEPLOY_SCRIPT" "$AUTH_GD"; then
    ok "zero spiritbound-internal references remain across bridge, deploy/release scripts, and auth_service.gd"
else
    bad "stale spiritbound-internal reference found"
fi

# --- 9: M24 App Store Compliance: NS*UsageDescription strip, branded launch screen, Apple scopes ---
for sc_label in "release_ios.sh:$RELEASE_SCRIPT" "deploy_ios.sh:$DEPLOY_SCRIPT"; do
    sc_name="${sc_label%%:*}"
    sc_path="${sc_label#*:}"
    if grep -qF 'UsageDescription' "$sc_path" && grep -qF 'if modified:' "$sc_path"; then
        ok "$sc_name strips empty NS*UsageDescription keys and writes on modified"
    else
        bad "$sc_name missing empty NS*UsageDescription stripping or modified write guard"
    fi
done

if grep -qF 'ITMS-90683' "$RELEASE_SCRIPT"; then
    ok "release_ios.sh asserts no empty NS*UsageDescription keys remain post-patch"
else
    bad "release_ios.sh missing post-patch empty NS*UsageDescription assertion"
fi

TMP_PLIST_USAGE="$(mktemp)"
python3 - "$TMP_PLIST_USAGE" "$RELEASE_SCRIPT" "$DEPLOY_SCRIPT" << 'PYEOF'
import plistlib, re, subprocess, sys

plist_path, release_sh, deploy_sh = sys.argv[1], sys.argv[2], sys.argv[3]

def extract_patch_python(sh_path):
    with open(sh_path, "r", encoding="utf-8") as f:
        src = f.read()
    m = re.search(r"python3 - \"\$PLIST\" << 'PYEOF'\n(.*?)\nPYEOF", src, re.S)
    assert m is not None, f"Could not find plist patch block in {sh_path}"
    return m.group(1)

for label, sh_path in [("release_ios.sh", release_sh), ("deploy_ios.sh", deploy_sh)]:
    patch_code = extract_patch_python(sh_path)

    # Case 1: spiritbound URL scheme MISSING + empty NS*UsageDescription keys present
    case1 = {
        "CFBundleIdentifier": "com.jiacong.spiritbound",
        "NSCameraUsageDescription": "",
        "NSMicrophoneUsageDescription": "   ",
        "NSPhotoLibraryUsageDescription": "",
        "NSUserTrackingUsageDescription": "Non-empty preserved",
    }
    with open(plist_path, "wb") as f:
        plistlib.dump(case1, f)
    res1 = subprocess.run([sys.executable, "-c", patch_code, plist_path], capture_output=True, text=True)
    assert res1.returncode == 0, f"{label} case1 failed: {res1.stderr}"
    with open(plist_path, "rb") as f:
        out1 = plistlib.load(f)
    for k in ("NSCameraUsageDescription", "NSMicrophoneUsageDescription", "NSPhotoLibraryUsageDescription"):
        assert k not in out1, f"{label} case1 left empty key {k}"
    assert out1.get("NSUserTrackingUsageDescription") == "Non-empty preserved", f"{label} case1 dropped non-empty usage key"
    assert any("spiritbound" in e.get("CFBundleURLSchemes", []) for e in out1.get("CFBundleURLTypes", [])), f"{label} case1 missing spiritbound scheme"

    # Case 2: spiritbound URL scheme ALREADY PRESENT + empty NS*UsageDescription keys present
    case2 = {
        "CFBundleIdentifier": "com.jiacong.spiritbound",
        "CFBundleURLTypes": [{
            "CFBundleURLName": "com.jiacong.spiritbound",
            "CFBundleURLSchemes": ["spiritbound"],
        }],
        "NSCameraUsageDescription": "",
        "NSMicrophoneUsageDescription": "",
        "NSPhotoLibraryUsageDescription": "\t\n",
    }
    with open(plist_path, "wb") as f:
        plistlib.dump(case2, f)
    res2 = subprocess.run([sys.executable, "-c", patch_code, plist_path], capture_output=True, text=True)
    assert res2.returncode == 0, f"{label} case2 failed: {res2.stderr}"
    with open(plist_path, "rb") as f:
        out2 = plistlib.load(f)
    for k in ("NSCameraUsageDescription", "NSMicrophoneUsageDescription", "NSPhotoLibraryUsageDescription"):
        assert k not in out2, f"{label} case2 left empty key {k} when spiritbound scheme already existed"
PYEOF
if [ $? -eq 0 ]; then
    ok "release_ios.sh and deploy_ios.sh strip empty NS*UsageDescription keys both when spiritbound URL scheme is missing and when already present"
else
    bad "empty NS*UsageDescription stripping test failed"
fi
rm -f "$TMP_PLIST_USAGE"

if grep -qF 'storyboard/custom_image@2x="res://icon.png"' "$PRESET" \
    && grep -qF 'storyboard/custom_image@3x="res://icon.png"' "$PRESET" \
    && grep -qF 'storyboard/use_custom_bg_color=true' "$PRESET" \
    && grep -qF 'storyboard/image_scale_mode=2' "$PRESET"; then
    ok "Godot/export_presets.cfg configures branded iOS Launch Screen storyboard with icon.png & custom bg color"
else
    bad "Godot/export_presets.cfg missing branded iOS Launch Screen storyboard settings"
fi

if grep -qF 'boot_splash/image="res://icon.png"' "$PROJECT_GODOT" \
    && grep -qF 'boot_splash/show_image=true' "$PROJECT_GODOT"; then
    ok "Godot/project.godot configures branded boot_splash/image=res://icon.png"
else
    bad "Godot/project.godot missing branded boot_splash/image"
fi

if [ -f "$BRIDGE_SWIFT" ]; then
    if grep -qF '.fullName' "$BRIDGE_SWIFT"; then
        bad "scripts/ios_native_bridge.swift still requests or reads .fullName (violates Privacy Policy)"
    else
        ok "scripts/ios_native_bridge.swift does not request or read .fullName"
    fi
fi

echo "== $PASS passed, $FAIL failed =="
[ "$FAIL" -eq 0 ] || exit 1
