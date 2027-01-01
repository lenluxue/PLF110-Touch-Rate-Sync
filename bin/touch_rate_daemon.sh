#!/system/bin/sh

set -u

SELF=$0
MODDIR=$(cd "${SELF%/*}/.." 2>/dev/null && pwd) || exit 1
STATE_DIR=${TRS_STATE_DIR:-/data/adb/touch_rate_sync}
PIDFILE=$STATE_DIR/pid
LOCKDIR=$STATE_DIR/lock
STATUS=$STATE_DIR/status
LOG=$STATE_DIR/daemon.log
MODE_FILE=$STATE_DIR/mode

POLL_INTERVAL=3
WATCHDOG_INTERVAL=1.5
RATE_MAP="30:120 60:120 90:180 120:288 144:360"
EFFECTIVE_RATE_MAP="120:288:300 144:360:320"
SUPPORTED_RATES="120 180 240 288 360"
FALLBACK=nearest_high
SCALE_NUM=5
SCALE_DEN=2
RESTORE_RATE=0
RESTORE_ON_EXIT=1
DRY_RUN=0
LOG_MAX_BYTES=131072
TOUCH_HIDL=/odm/bin/touchHidlTest
TOUCH_NODE=182
HIDL_DEVICE=0
ALLOWED_MODELS=PLF110
ALLOWED_PROJECTS=24825

CONFIG_FILE=${TRS_CONFIG:-$MODDIR/config.conf}
[ -f "$CONFIG_FILE" ] && . "$CONFIG_FILE"

mkdir -p "$STATE_DIR" 2>/dev/null || exit 1
chmod 0700 "$STATE_DIR" 2>/dev/null || true

log() {
    if [ -f "$LOG" ]; then
        size=$(wc -c < "$LOG" 2>/dev/null | tr -d ' ')
        case "$size" in
            ''|*[!0-9]*) size=0 ;;
        esac
        if [ "$size" -gt "$LOG_MAX_BYTES" ]; then
            mv -f "$LOG" "$LOG.1" 2>/dev/null || true
        fi
    fi
    printf '%s %s\n' "$(date '+%F %T')" "$*" >> "$LOG" 2>/dev/null || true
}

if [ ! -r "$MODDIR/bin/rate_logic.sh" ]; then
    log "ERROR missing rate_logic.sh"
    exit 1
fi
. "$MODDIR/bin/rate_logic.sh"

validate_config() {
    if is_uint "$LOG_MAX_BYTES"; then
        LOG_MAX_BYTES=$(normalize_uint "$LOG_MAX_BYTES")
    fi
    if ! is_uint "$LOG_MAX_BYTES" || [ "$LOG_MAX_BYTES" -lt 1 ]; then
        LOG_MAX_BYTES=131072
    fi

    if is_uint "$POLL_INTERVAL"; then
        POLL_INTERVAL=$(normalize_uint "$POLL_INTERVAL")
    fi
    if ! is_uint "$POLL_INTERVAL" || [ "$POLL_INTERVAL" -lt 1 ]; then
        log "WARNING invalid POLL_INTERVAL=${POLL_INTERVAL:-empty}; using 3"
        POLL_INTERVAL=3
    fi

    if ! is_positive_number "$WATCHDOG_INTERVAL"; then
        log "WARNING invalid WATCHDOG_INTERVAL=${WATCHDOG_INTERVAL:-empty}; using 1.5"
        WATCHDOG_INTERVAL=1.5
    fi

    if ! is_uint "$RESTORE_RATE"; then
        log "WARNING invalid RESTORE_RATE=${RESTORE_RATE:-empty}; using 0"
        RESTORE_RATE=0
    fi
    RESTORE_RATE=$(normalize_uint "$RESTORE_RATE")

    if ! is_uint "$SCALE_NUM"; then
        log "WARNING invalid SCALE_NUM=${SCALE_NUM:-empty}; using 5"
        SCALE_NUM=5
    fi
    SCALE_NUM=$(normalize_uint "$SCALE_NUM")

    if is_uint "$SCALE_DEN"; then
        SCALE_DEN=$(normalize_uint "$SCALE_DEN")
    fi
    if ! is_uint "$SCALE_DEN" || [ "$SCALE_DEN" -lt 1 ]; then
        log "WARNING invalid SCALE_DEN=${SCALE_DEN:-empty}; using 2"
        SCALE_DEN=2
    fi

    case "$FALLBACK" in
        nearest|nearest_high|floor|ceil) ;;
        *)
            log "WARNING invalid FALLBACK=${FALLBACK:-empty}; using nearest_high"
            FALLBACK=nearest_high
            ;;
    esac

    case "$RESTORE_ON_EXIT" in
        0|1) ;;
        *)
            log "WARNING invalid RESTORE_ON_EXIT=${RESTORE_ON_EXIT:-empty}; using 1"
            RESTORE_ON_EXIT=1
            ;;
    esac

    case "$DRY_RUN" in
        0|1) ;;
        *)
            log "WARNING invalid DRY_RUN=${DRY_RUN:-empty}; using 0"
            DRY_RUN=0
            ;;
    esac

    valid_rates=
    for rate in $SUPPORTED_RATES; do
        is_uint "$rate" || continue
        rate=$(normalize_uint "$rate")
        valid_rates=${valid_rates:+$valid_rates }$rate
    done
    if [ -z "$valid_rates" ]; then
        log "WARNING invalid SUPPORTED_RATES; using defaults"
        valid_rates="120 180 240 288 360"
    fi
    SUPPORTED_RATES=$valid_rates
}

validate_config

if [ ! -r "$MODDIR/bin/device_check.sh" ]; then
    log "ERROR missing device_check.sh"
    exit 1
fi
. "$MODDIR/bin/device_check.sh"
if ! device_check; then
    log "device check failed: $DEVICE_SUMMARY"
    exit 1
fi

log_limited() {
    now=$(date +%s)
    if [ $((now - LAST_LOG_ERR)) -ge 60 ]; then
        log "$*"
        LAST_LOG_ERR=$now
    fi
}

read_rate() {
    local rate_output=
    rate_output=$(/system/bin/timeout 2 "$TOUCH_HIDL" -c rb "$HIDL_DEVICE" "$TOUCH_NODE" 2>&1) || {
        RATE_VALUE=
        return 1
    }
    parse_rate_output "$rate_output"
}

write_rate() {
    want=$1
    reason=$2
    LAST_REASON=$reason

    if [ "$DRY_RUN" = 1 ]; then
        log "DRY-RUN target=$want reason=$reason"
        return 0
    fi

    log "write rate=$want reason=$reason"
    /system/bin/timeout 2 "$TOUCH_HIDL" -c wb "$HIDL_DEVICE" "$TOUCH_NODE" "$want" >/dev/null 2>&1 || true
    sleep 0.12
    read_rate 2>/dev/null || true
    got=$RATE_VALUE
    if [ "$got" = "$want" ]; then
        CURRENT=$got
        log "verified rate=$want"
        return 0
    fi

    sleep 0.25
    /system/bin/timeout 2 "$TOUCH_HIDL" -c wb "$HIDL_DEVICE" "$TOUCH_NODE" "$want" >/dev/null 2>&1 || true
    sleep 0.12
    read_rate 2>/dev/null || true
    got=$RATE_VALUE
    if [ "$got" = "$want" ]; then
        CURRENT=$got
        log "verified rate=$want after retry"
        return 0
    fi

    CURRENT=${got:--}
    log "ERROR rate=$want readback=${got:-unknown}"
    return 1
}

read_display() {
    local display_output= display_line=
    display_output=$(/system/bin/timeout 4 cmd display get-displays 2>/dev/null) || display_output=
    while IFS= read -r display_line; do
        case "$display_line" in
            'Display id '*) break ;;
        esac
    done <<EOF
$display_output
EOF
    case "$display_line" in
        'Display id '*) ;;
        *)
            display_output=$(/system/bin/timeout 5 dumpsys display 2>/dev/null) || display_output=
            display_line=$(printf '%s\n' "$display_output" | grep -m 1 'DisplayDeviceInfo{.*renderFrameRate ' | head -n 1)
            [ -n "$display_line" ] || return 1
            log_limited "cmd display failed; using dumpsys fallback"
            ;;
    esac
    parse_display_record "$display_line"
}

read_screen_fallback() {
    wake=$(/system/bin/timeout 3 dumpsys power 2>/dev/null | sed -n 's/.*mWakefulness=\([A-Za-z_]*\).*/\1/p' | head -n 1)
    case "$wake" in
        Awake) SCREEN_STATE=ON ;;
        '') return 1 ;;
        *) SCREEN_STATE=OFF ;;
    esac
    return 0
}

status_write() {
    {
        printf 'time=%s\n' "$(date '+%F %T')"
        printf 'screen=%s\n' "$SCREEN_STATE"
        printf 'refresh=%s\n' "$REFRESH"
        printf 'mode=%s\n' "$MODE"
        printf 'node_target=%s\n' "$TARGET"
        printf 'effective_target=%s\n' "$EFFECTIVE_TARGET"
        printf 'node_current=%s\n' "$CURRENT"
        printf 'last_reason=%s\n' "$LAST_REASON"
        printf 'dry_run=%s\n' "$DRY_RUN"
        printf 'device=%s\n' "$DEVICE_SUMMARY"
        printf 'pid=%s\n' "$$"
    } > "$STATUS.tmp" 2>/dev/null && mv -f "$STATUS.tmp" "$STATUS" 2>/dev/null || rm -f "$STATUS.tmp"
}

is_running_daemon() {
    pid=$1
    [ -n "$pid" ] || return 1
    [ -r "/proc/$pid/cmdline" ] || return 1
    tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | grep -q 'touch_rate_daemon.sh'
}

if ! mkdir "$LOCKDIR" 2>/dev/null; then
    oldpid=$(cat "$PIDFILE" 2>/dev/null || true)
    if is_running_daemon "$oldpid"; then
        exit 0
    fi
    rm -rf "$LOCKDIR"
    mkdir "$LOCKDIR" 2>/dev/null || exit 1
fi
echo $$ > "$PIDFILE"

cleanup() {
    trap - EXIT INT TERM HUP
    if [ "${RESTORE_ON_EXIT:-1}" = 1 ] && [ "${DRY_RUN:-0}" != 1 ]; then
        write_rate "$RESTORE_RATE" "exit" || true
    fi
    rm -f "$PIDFILE"
    rmdir "$LOCKDIR" 2>/dev/null || true
}

on_signal() {
    cleanup
    exit 0
}

trap cleanup EXIT
trap on_signal INT TERM HUP

if [ ! -x "$TOUCH_HIDL" ]; then
    log "ERROR missing touch control binary: $TOUCH_HIDL"
    exit 1
fi

NEXT_POLL=0
LAST_LOG_ERR=0
HAVE_DISPLAY=0
SCREEN_STATE=UNKNOWN
REFRESH=0
TARGET=$RESTORE_RATE
EFFECTIVE_TARGET=$RESTORE_RATE
CURRENT=-
LAST_APPLIED=-
LAST_REASON=startup
MODE=2.5
LAST_MODE=

read_mode
LAST_MODE=$MODE
log "start pid=$$ config=$CONFIG_FILE dry_run=$DRY_RUN mode=$MODE device=$DEVICE_SUMMARY"
status_write

while :; do
    if [ -e "$MODDIR/disable" ]; then
        log "disable file found, exiting"
        break
    fi
    if [ -e "$MODDIR/remove" ]; then
        log "remove file found, exiting"
        break
    fi

    now=$(date +%s)
    if [ "$now" -ge "$NEXT_POLL" ]; then
        read_mode
        if [ "$MODE" != "$LAST_MODE" ]; then
            log "mode=$MODE"
            LAST_MODE=$MODE
        fi
        if read_display; then
            HAVE_DISPLAY=1
        else
            log_limited "display read failed"
            read_screen_fallback || true
        fi

        if [ "$HAVE_DISPLAY" = 1 ] && [ "$SCREEN_STATE" = ON ] && [ "$REFRESH" -gt 0 ]; then
            TARGET=$(target_for_mode "$REFRESH" "$MODE")
            EFFECTIVE_TARGET=$(effective_for_target "$REFRESH" "$TARGET")
        else
            TARGET=$RESTORE_RATE
            EFFECTIVE_TARGET=$TARGET
        fi

        NEXT_POLL=$((now + POLL_INTERVAL))
        status_write
    fi

    if [ "$DRY_RUN" = 1 ]; then
        if [ "$TARGET" != "$LAST_APPLIED" ]; then
            log "DRY-RUN target=$TARGET refresh=$REFRESH screen=$SCREEN_STATE"
            LAST_APPLIED=$TARGET
            status_write
        fi
        sleep "$WATCHDOG_INTERVAL"
        continue
    fi

    if [ "$HAVE_DISPLAY" = 1 ] && [ "$SCREEN_STATE" = ON ] && [ "$TARGET" -gt 0 ]; then
        read_rate 2>/dev/null || true
        CURRENT=$RATE_VALUE
        if [ "$CURRENT" != "$TARGET" ]; then
            if write_rate "$TARGET" "sync refresh=$REFRESH current=${CURRENT:-unknown} effective=$EFFECTIVE_TARGET"; then
                LAST_APPLIED=$TARGET
            fi
            status_write
        fi
    else
        if [ "$LAST_APPLIED" != "$RESTORE_RATE" ]; then
            read_rate 2>/dev/null || true
            CURRENT=$RATE_VALUE
            if [ "$CURRENT" != "$RESTORE_RATE" ]; then
                if write_rate "$RESTORE_RATE" "inactive screen=$SCREEN_STATE"; then
                    LAST_APPLIED=$RESTORE_RATE
                fi
            else
                LAST_APPLIED=$RESTORE_RATE
            fi
            status_write
        fi
    fi

    sleep "$WATCHDOG_INTERVAL"
done
