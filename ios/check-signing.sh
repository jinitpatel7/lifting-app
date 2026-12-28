#!/bin/bash
# Checks that a built Setline.app can be installed on a phone and its paired Watch.
#
#   ios/check-signing.sh <path to Setline.app> [Watch UDID] [iPhone UDID]
#
# Exits 0 when everything passes, 1 when a check fails and 2 for wrong arguments.
# Without a Watch UDID it cannot tell whether the Watch will accept the app, and says so.
set -uo pipefail

usage() { echo "Usage: $0 <path to Setline.app> [Watch UDID] [iPhone UDID]" >&2; exit 2; }

[ $# -ge 1 ] && [ $# -le 3 ] || usage
app="${1%/}"
watch_udid="${2:-}"
phone_udid="${3:-}"
[ -f "$app/Info.plist" ] || { echo "Not an app bundle: $app" >&2; exit 2; }

failures=0
fail() { echo "  FAIL  $1"; failures=$((failures + 1)); }
pass() { echo "  ok    $1"; }

profile=$(mktemp)
trap 'rm -f "$profile"' EXIT

info() { plutil -extract "$2" raw -o - "$1/Info.plist" 2>/dev/null; }

# check_bundle <bundle> <device UDID or empty> <device name>
check_bundle() {
    local bundle="$1" udid="$2" device="$3" output expiry expiry_seconds
    echo "$(basename "$bundle") ($(info "$bundle" CFBundleIdentifier))"

    if output=$(codesign --verify --strict "$bundle" 2>&1); then
        pass "signature is valid"
    else
        fail "signature: $output"
    fi

    if ! security cms -D -i "$bundle/embedded.mobileprovision" > "$profile" 2>/dev/null; then
        fail "no readable provisioning profile"
        return
    fi

    expiry=$(plutil -extract ExpirationDate raw -o - "$profile")
    if ! expiry_seconds=$(date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$expiry" +%s 2>/dev/null); then
        fail "could not read the profile's expiry date"
    elif [ "$expiry_seconds" -le "$(date +%s)" ]; then
        fail "profile expired $expiry"
    else
        pass "profile expires $expiry"
    fi

    [ -n "$udid" ] || return
    if plutil -extract ProvisionedDevices xml1 -o - "$profile" 2>/dev/null | grep -qiF "<string>$udid</string>"; then
        pass "profile includes the $device"
    else
        fail "profile does not include the $device ($udid), so it will refuse this app"
    fi
}

check_bundle "$app" "$phone_udid" iPhone
for extension in "$app"/PlugIns/*.appex; do
    [ -d "$extension" ] && check_bundle "$extension" "$phone_udid" iPhone
done

watch_found=false
for watch in "$app"/Watch/*.app; do
    [ -d "$watch" ] || continue
    watch_found=true
    check_bundle "$watch" "$watch_udid" "Apple Watch"
    for extension in "$watch"/PlugIns/*.appex; do
        [ -d "$extension" ] && check_bundle "$extension" "$watch_udid" "Apple Watch"
    done

    if [ "$(info "$watch" WKCompanionAppBundleIdentifier)" = "$(info "$app" CFBundleIdentifier)" ]; then
        pass "companion bundle ID matches the iPhone app"
    else
        fail "companion bundle ID does not match the iPhone app"
    fi
    for key in CFBundleShortVersionString CFBundleVersion; do
        if [ "$(info "$watch" "$key")" = "$(info "$app" "$key")" ]; then
            pass "$key matches the iPhone app"
        else
            fail "$key does not match the iPhone app"
        fi
    done
done
$watch_found || { echo "Watch app"; fail "no Watch app is embedded"; }

echo
if [ "$failures" -gt 0 ]; then
    echo "FAILED: $failures problem(s)."
    exit 1
fi
if [ -z "$watch_udid" ]; then
    echo "Passed, but no Watch UDID was given, so whether the Watch will accept the app is NOT checked."
else
    echo "PASSED"
fi
