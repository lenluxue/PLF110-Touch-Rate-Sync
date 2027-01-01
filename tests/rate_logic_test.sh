#!/system/bin/sh

set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/bin/rate_logic.sh"

assertions=0
assert_eq() {
    label=$1
    expected=$2
    actual=$3
    if [ "$expected" != "$actual" ]; then
        printf 'FAIL %s: expected <%s>, got <%s>\n' "$label" "$expected" "$actual" >&2
        exit 1
    fi
    assertions=$((assertions + 1))
}

RATE_MAP="30:120 60:120 90:180 120:288 144:360"
EFFECTIVE_RATE_MAP="120:288:300 144:360:320"
SUPPORTED_RATES="120 180 240 288 360"
FALLBACK=nearest_high
SCALE_NUM=5
SCALE_DEN=2

assert_eq '30Hz target' 120 "$(target_for_refresh 30)"
assert_eq '60Hz target' 120 "$(target_for_refresh 60)"
assert_eq '90Hz target' 180 "$(target_for_refresh 90)"
assert_eq '120Hz target' 288 "$(target_for_refresh 120)"
assert_eq '144Hz target' 360 "$(target_for_refresh 144)"
assert_eq '120:288 label' 300 "$(effective_for_target 120 288)"
assert_eq '144:360 label' 320 "$(effective_for_target 144 360)"
assert_eq 'unknown label' 120 "$(effective_for_target 120 120)"
assert_eq 'normalize 0008' 8 "$(normalize_uint 0008)"
assert_eq 'normalize 000' 0 "$(normalize_uint 000)"
assert_eq 'leading-zero map value' 288 "$(RATE_MAP='120:0288' target_for_refresh 120)"

RATE_MAP='120:999'
if target_from_map 120 >/dev/null 2>&1; then
    printf 'FAIL unsupported mapped rate accepted\n' >&2
    exit 1
fi
assertions=$((assertions + 1))

RATE_MAP="30:120 60:120 90:180 120:288 144:360"
FALLBACK=ceil
assert_eq 'unmapped fallback' 288 "$(target_for_refresh 100)"

RATE_MAP="30:120 60:120 90:180 120:288 144:360"
FALLBACK=nearest_high
SCALE_NUM=5
SCALE_DEN=2
RESTORE_RATE=0
assert_eq '2.5x baseline 120' 288 "$(target_for_mode 120 2.5)"
assert_eq '2x 120' 240 "$(target_for_mode 120 2)"
assert_eq '2x 144' 288 "$(target_for_mode 144 2)"
assert_eq '1.5x 120' 180 "$(target_for_mode 120 1.5)"
assert_eq '1.5x 144' 240 "$(target_for_mode 144 1.5)"
assert_eq 'global 360' 360 "$(target_for_mode 60 360)"
assert_eq 'stock restore' 0 "$(target_for_mode 120 stock)"

MODE_FILE=${TMPDIR:-/tmp}/rate_logic_mode.$$
printf '2\n' > "$MODE_FILE"
read_mode
assert_eq 'read mode 2' 2 "$MODE"
printf 'bad\n' > "$MODE_FILE"
read_mode
assert_eq 'invalid mode defaults to 2.5' 2.5 "$MODE"
rm -f "$MODE_FILE"

parse_rate_output "binder: support
report rate = 288"
assert_eq 'rate readback' 288 "$RATE_VALUE"
if parse_rate_output 'no digits here'; then
    printf 'FAIL invalid readback accepted\n' >&2
    exit 1
fi
assert_eq 'invalid readback clears value' '' "$RATE_VALUE"
assertions=$((assertions + 1))

parse_display_record 'Display id 0, state ON, renderFrameRate 120.00001, supportedRefreshRates []'
assert_eq 'display refresh rounded' 120 "$REFRESH"
assert_eq 'display state' ON "$SCREEN_STATE"

parse_display_record 'DisplayDeviceInfo{"内置屏幕": uniqueId="local:0", modeId 3, renderFrameRate 144.00002, hasArrSupport false, state ON, committedState ON}'
assert_eq 'dumpsys display refresh' 144 "$REFRESH"
assert_eq 'dumpsys display state' ON "$SCREEN_STATE"

parse_display_record 'DisplayDeviceInfo{"内置屏幕", modeId 3, renderFrameRate 59.6, state OFF, committedState OFF}'
assert_eq 'display rounding boundary' 60 "$REFRESH"
assert_eq 'display off state' OFF "$SCREEN_STATE"

if parse_display_record 'no render rate'; then
    printf 'FAIL invalid display accepted\n' >&2
    exit 1
fi
assertions=$((assertions + 1))

printf 'PASS %s assertions\n' "$assertions"
