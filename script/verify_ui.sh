#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$ROOT"
DIR="$(mktemp -d "$ROOT/.build/ui-probe.XXXXXX")"
BLINK_FRAMES=3
CAPTURE_MODE=key
for argument in "$@"; do
    if [[ "$argument" == --keep-frames ]]; then
        BLINK_FRAMES=100
        CAPTURE_MODE=full
    fi
done
printf '%s\n' "$CAPTURE_MODE" > "$DIR/capture-mode.txt"
mkdir -p "$DIR/Fixture.app/Contents/MacOS" "$DIR/Fixture.app/Contents/Resources" "$DIR/module"
cp "$ROOT/Support/RestABit.icns" "$DIR/Fixture.app/Contents/Resources/Fixture.icns"
CACHE="$DIR/module"
CLANG_MODULE_CACHE_PATH="$CACHE" swiftc -parse-as-library -module-cache-path "$CACHE" script/FocusFixture.swift     -o "$DIR/Fixture.app/Contents/MacOS/Fixture"
FIXTURE_ID="local.restabit.fixture.$(uuidgen | tr '[:upper:]' '[:lower:]')"
/usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string $FIXTURE_ID"     -c 'Add :CFBundleExecutable string Fixture' -c 'Add :CFBundlePackageType string APPL'     -c 'Add :CFBundleName string Rest a Bit Fixture' -c 'Add :CFBundleIconFile string Fixture' "$DIR/Fixture.app/Contents/Info.plist" >/dev/null
codesign --force --sign - "$DIR/Fixture.app"
cleanup() {
    local process probe_pid
    if [[ ! -s "$DIR/result.txt" && -s "$DIR/probe-pid.txt" ]]; then
        probe_pid="$(cat "$DIR/probe-pid.txt")"
        if [[ "$probe_pid" =~ ^[0-9]+$ ]] &&
           [[ "$(ps -p "$probe_pid" -o comm=)" == "$ROOT/dist/Rest a Bit.app/Contents/MacOS/RestABit" ]]; then
            kill "$probe_pid" 2>/dev/null || true
        fi
    fi
    for process in $(pgrep -x Fixture || true); do
        if [[ "$(ps -p "$process" -o comm=)" == "$DIR/Fixture.app/Contents/MacOS/Fixture" ]]; then
            kill "$process" 2>/dev/null || true
        fi
    done
}
trap cleanup EXIT
open -n "$DIR/Fixture.app" --args "$DIR"
for _ in {1..50}; do
    [[ ! -s "$DIR/fixture-ready.txt" ]] || break
    sleep 0.2
done
if [[ ! -s "$DIR/fixture-ready.txt" ]]; then
    echo "Fixture did not become frontmost. Probe directory: $DIR" >&2
    exit 1
fi
PID="$(cat "$DIR/fixture-ready.txt")"
open -g -n "$ROOT/dist/Rest a Bit.app" --args --ui-probe "$DIR" "$PID" "$@"
for _ in {1..510}; do
    [[ ! -s "$DIR/result.txt" ]] || break
    sleep 0.2
done
echo "Probe directory: $DIR"
if [[ ! -s "$DIR/result.txt" ]]; then
    echo "Rest a Bit UI probe did not finish." >&2
    exit 1
fi
cat "$DIR/result.txt"
rg -q '^Menu and application identity match: true' "$DIR/result.txt"
rg -q '^Settings title matches: true' "$DIR/result.txt"
rg -q '^Synthetic previous settings migrate and persist: true$' "$DIR/result.txt"
rg -q '^Damaged settings recover valid values and retain a backup: true$' "$DIR/result.txt"
rg -q '^A resumed sample discards a stale walk and preserves wear verification: true$' "$DIR/result.txt"
rg -q '^Manual rest preserves an unconfirmed water reminder: true$' "$DIR/result.txt"
rg -q '^Early focus loss leaves the break pending: true$' "$DIR/result.txt"
rg -q '^Merged alert includes blink in both languages and retires both timers: true$' "$DIR/result.txt"
if cmp -s "$DIR/merged-blink-english.png" "$DIR/merged-blink-chinese.png"; then
    echo "The visible merged reminder did not change language." >&2
    exit 1
fi
rg -q '^Interrupted invitation stays pending and completed manual practice counts: true$' "$DIR/result.txt"
rg -q '^Centered shoulder break waits for consent, renders cues, and closes: true$' "$DIR/result.txt"
for layout in water left right bottom top topLeft topRight bottomLeft bottomRight; do
    [[ -s "$DIR/layout-$layout.txt" ]]
done
for pose in sideBend cowFace; do
    if cmp -s "$DIR/shoulders-$pose.png" "$DIR/shoulders-$pose-second.png"; then
        echo "Shoulder guide failed to switch sides for $pose." >&2
        exit 1
    fi
done
rg -q '^Menu and hover distinguish timed inactivity and headphone status: true$' "$DIR/result.txt"
rg -q '^Walking dismisses standing, preserves the eye reminder and shows the reset: true$' "$DIR/result.txt"
rg -q '^AirPods cue stays visible for six seconds and yields to the timed guide: true$' "$DIR/result.txt"
rg -q '^AirPods Pro icon and compatibility details open: true$' "$DIR/result.txt"
rg -q '^AirPods test reports monitoring pause and clears the message on retry: true$' "$DIR/result.txt"
rg -q '^Forward direction sprite sets loaded: true$' "$DIR/result.txt"
rg -q '^Only the current presentation deadline fires: true$' "$DIR/result.txt"
rg -q '^Live language english updated: true$' "$DIR/result.txt"
rg -q '^Live language chinese updated: true$' "$DIR/result.txt"
[[ "$(rg -c 'captured [0-9]+ stage frames and card=true, kept editor frontmost=true' "$DIR/result.txt")" == 8 ]]
[[ "$(rg -c 'arrived at the center and kept animation click-through: true' "$DIR/result.txt")" == 8 ]]
[[ "$(rg -c 'slows down before stopping: true' "$DIR/result.txt")" == 8 ]]
[[ "$(rg -c 'keeps forward heading: true' "$DIR/result.txt")" == 8 ]]
[[ "$(rg -c 'cue fits its own content: true' "$DIR/result.txt")" == 8 ]]
rg -q '^Combined English cue fits beside the fox: true$' "$DIR/result.txt"
rg -q '^English stand fallback fits: true$' "$DIR/result.txt"
rg -q '^English water fallback fits: true$' "$DIR/result.txt"
rg -q '^Excluded app appears after sheet closes without reopening settings: true$' "$DIR/result.txt"
rg -q '^Running app menu adds the fixture and filters existing exclusions: true$' "$DIR/result.txt"
rg -q '^Running app filter hides system services and keeps user apps: true$' "$DIR/result.txt"
rg -q '^Native full-screen pause, toggle, and exit verified: true$' "$DIR/result.txt"
rg -q '^Centered pelvic practice waits for consent, renders both phases, and closes: true$' "$DIR/result.txt"
for stage in ready-english ready scheduled prepare squeeze scheduled-squeeze squeeze-english release-english release finished reduced; do
    [[ -s "$DIR/practice-card-$stage.png" ]]
done
for pair in ready:scheduled ready:prepare prepare:squeeze squeeze:release release:finished squeeze:squeeze-english; do
    if cmp -s "$DIR/practice-card-${pair%:*}.png" "$DIR/practice-card-${pair#*:}.png"; then
        echo "Practice card failed to change between $pair." >&2
        exit 1
    fi
done
[[ -s "$DIR/shoulders-elbow-closed.png" && -s "$DIR/shoulders-elbowOpenClose.png" ]]
rg -q '^Automatic reminder held for the excluded foreground app: true$' "$DIR/result.txt"
rg -q '^Excluded icon and nested helper matching verified: true$' "$DIR/result.txt"
rg -q '^Scheduled edge reminder skips overlapping blink: true$' "$DIR/result.txt"
rg -q '^Blink stage is centered and click-through: true$' "$DIR/result.txt"
rg -q "^Blink captured $BLINK_FRAMES frames and kept editor frontmost: true$" "$DIR/result.txt"
rg -q '^Blink closed on its own: true$' "$DIR/result.txt"
rg -q '^Reduced-motion blink rendered: true$' "$DIR/result.txt"
rg -q '^Blink style rise rendered: true$' "$DIR/result.txt"
rg -q '^Blink style sway rendered: true$' "$DIR/result.txt"
rg -q '^Rest illustration hills loaded: true$' "$DIR/result.txt"
rg -q '^Rest illustration shore rendered: true$' "$DIR/result.txt"
rg -q '^Rest illustration grove rendered: true$' "$DIR/result.txt"
rg -q '^Dark illustration and callout rendered: true$' "$DIR/result.txt"
rg -q '^Login item registration states verified without changing login items: true$' "$DIR/result.txt"
rg -q '^Water scene is centered and leaves focus on the editor: true$' "$DIR/result.txt"
rg -q '^Water cue fits its complete English text: true$' "$DIR/result.txt"
rg -q '^Water confirmation works after switching to Chinese and only the button dismisses: true$' "$DIR/result.txt"
rg -q '^Status icon hover does not show the app name: true$' "$DIR/result.txt"
rg -q '^Native status hover countdown, localization, pause and menu dismissal: true$' "$DIR/result.txt"
rg -q '^Optional menu-bar progress, pause, snooze and static fallback verified: true$' "$DIR/result.txt"
rg -q '^Enabled menu-bar progress settings rendered in dark mode: true$' "$DIR/result.txt"
rg -q '^Closed settings rebuilds at the same position: true$' "$DIR/result.txt"
rg -q '^English standing break rendered: true$' "$DIR/result.txt"
rg -q '^Chinese standing break rendered: true$' "$DIR/result.txt"
rg -q '^Custom eye break duration used by the countdown: true$' "$DIR/result.txt"
rg -q '^Custom standing break duration used by the countdown: true$' "$DIR/result.txt"
rg -q '^Rest covers the screen above the menu bar: true$' "$DIR/result.txt"
rg -q '^Rest progress fox cycles through all three poses: true$' "$DIR/result.txt"
rg -q '^Rest progress fox slows down on longer breaks: true$' "$DIR/result.txt"
rg -q '^Reduced-motion progress fox uses a still pose: true$' "$DIR/result.txt"
rg -q '^Rest countdown decreased with the running deadline: true' "$DIR/result.txt"
rg -q '^Rest panel became key: true$' "$DIR/result.txt"
rg -q '^Rest rendered: true$' "$DIR/result.txt"
rg -q '^Rest closed on Escape: true$' "$DIR/result.txt"
rg -q '^Synthetic editor frontmost after Escape: true$' "$DIR/result.txt"
rg -q '^Rest closed on its own and returned to editor: true$' "$DIR/result.txt"
rg -q '^Settings rendered: true$' "$DIR/result.txt"
rg -q '^About opens from the menu, updates language and closes: true$' "$DIR/result.txt"
if cmp -s "$DIR/about-chinese.png" "$DIR/about-english.png"; then
    echo "About content did not change when its language changed." >&2
    exit 1
fi
[[ -s "$DIR/editor-return.png" ]]
typed="$(cat "$DIR/fixture-typed.txt")"
echo "Synthetic editor received $typed local key events"
[[ "$typed" -ge 15 ]]
