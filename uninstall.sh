#!/system/bin/sh

MODDIR=${0%/*}
STATE_DIR=${TRS_STATE_DIR:-/data/adb/touch_rate_sync}
CONFIG_FILE=${TRS_CONFIG:-$MODDIR/config.conf}
TOUCH_HIDL=/odm/bin/touchHidlTest
TOUCH_NODE=182
HIDL_DEVICE=0

[ -f "$CONFIG_FILE" ] && . "$CONFIG_FILE"

is_daemon() {
    case "$1" in
        ''|*[!0-9]*) return 1 ;;
    esac
    [ -r "/proc/$1/cmdline" ] || return 1
    tr '\0' ' ' < "/proc/$1/cmdline" 2>/dev/null | grep -q 'touch_rate_daemon.sh'
}

if [ -f "$STATE_DIR/pid" ]; then
    pid=$(cat "$STATE_DIR/pid" 2>/dev/null)
    if is_daemon "$pid"; then
        kill "$pid" 2>/dev/null
    fi
    sleep 1
fi

/system/bin/timeout 2 "$TOUCH_HIDL" -c wb "$HIDL_DEVICE" "$TOUCH_NODE" 0 >/dev/null 2>&1
rm -rf "$STATE_DIR"
