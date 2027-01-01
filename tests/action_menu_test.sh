#!/system/bin/sh

set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=${TMPDIR:-/tmp}/trs_action_menu.$$
FAKE=$WORK/bin
STATE=$WORK/state
QUEUE=$WORK/queue
mkdir -p "$FAKE" "$STATE"
trap 'rm -rf "$WORK"' EXIT HUP INT TERM

cat > "$FAKE/getevent" <<'EOF'
#!/bin/sh
Q=${FAKE_QUEUE:?}
[ -s "$Q" ] || exit 1
line=$(head -n 1 "$Q")
tail -n +2 "$Q" > "$Q.tmp"
mv "$Q.tmp" "$Q"
printf '%s\n' "$line"
EOF
chmod +x "$FAKE/getevent"

DOWN='/dev/input/event1: EV_KEY KEY_VOLUMEDOWN DOWN'
UP='/dev/input/event1: EV_KEY KEY_VOLUMEUP DOWN'
POWER='/dev/input/event1: EV_KEY KEY_POWER DOWN'

run_action() {
    : > "$QUEUE"
    for ev in "$@"; do
        printf '%s\n' "$ev" >> "$QUEUE"
    done
    PATH="$FAKE:$PATH" \
    TRS_STATE_DIR="$STATE" \
    TRS_ACTION_WAIT=0 \
    FAKE_QUEUE="$QUEUE" \
        sh "$ROOT/action.sh" >/dev/null 2>&1
}

assertions=0
assert_mode() {
    label=$1
    expected=$2
    shift 2
    rm -f "$STATE/mode"
    run_action "$@"
    actual=$(cat "$STATE/mode" 2>/dev/null || true)
    if [ "$actual" != "$expected" ]; then
        printf 'FAIL %s: expected <%s>, got <%s>\n' "$label" "$expected" "$actual" >&2
        exit 1
    fi
    assertions=$((assertions + 1))
}

assert_mode 'select baseline' 2.5 "$POWER"
assert_mode 'select 2x' 2 "$DOWN" "$POWER"
assert_mode 'select 1.5x' 1.5 "$DOWN" "$DOWN" "$POWER"
assert_mode 'select stock' stock "$DOWN" "$DOWN" "$DOWN" "$POWER"
assert_mode 'select 360' 360 "$DOWN" "$DOWN" "$DOWN" "$DOWN" "$POWER"
assert_mode 'volume up wraps to exit and leaves mode unchanged' '' "$UP" "$POWER"

printf 'PASS %s assertions\n' "$assertions"
