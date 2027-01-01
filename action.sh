#!/system/bin/sh

MODDIR=${0%/*}
STATE_DIR=${TRS_STATE_DIR:-/data/adb/touch_rate_sync}
MODE_FILE=$STATE_DIR/mode
DIAG="$MODDIR/bin/collect_diag.sh"
CONFIG_FILE=${TRS_CONFIG:-$MODDIR/config.conf}
GETEVENT=${TRS_GETEVENT:-getevent}

RATE_MAP="30:120 60:120 90:180 120:288 144:360"
EFFECTIVE_RATE_MAP="120:288:300 144:360:320"
SUPPORTED_RATES="120 180 240 288 360"
FALLBACK=nearest_high
SCALE_NUM=5
SCALE_DEN=2
RESTORE_RATE=0
[ -f "$CONFIG_FILE" ] && . "$CONFIG_FILE"
[ -r "$MODDIR/bin/rate_logic.sh" ] && . "$MODDIR/bin/rate_logic.sh"

MENU_COUNT=7
MODE=2.5
if command -v read_mode >/dev/null 2>&1; then
    read_mode
fi
CURRENT_MODE=$MODE

REFRESH_NOW=0
if [ -r "$STATE_DIR/status" ]; then
    while IFS= read -r status_line; do
        case "$status_line" in
            refresh=*) REFRESH_NOW=${status_line#refresh=} ;;
        esac
    done < "$STATE_DIR/status"
fi
case "$REFRESH_NOW" in
    ''|*[!0-9]*) REFRESH_NOW=0 ;;
esac

menu_mode() {
    case "$1" in
        1) printf '2.5\n' ;;
        2) printf '2\n' ;;
        3) printf '1.5\n' ;;
        4) printf 'stock\n' ;;
        5) printf '360\n' ;;
        6) printf 'diag\n' ;;
        7) printf 'exit\n' ;;
    esac
}

menu_label() {
    case "$1" in
        1) printf '2.5×（当前基准）' ;;
        2) printf '2×（刷新率×2）' ;;
        3) printf '1.5×（刷新率×1.5）' ;;
        4) printf '原厂（恢复默认）' ;;
        5) printf '全局 360' ;;
        6) printf '打包诊断包' ;;
        7) printf '退出' ;;
    esac
}

preview_target() {
    mode=$1
    if [ "$REFRESH_NOW" -gt 0 ] 2>/dev/null && command -v target_for_mode >/dev/null 2>&1; then
        target_for_mode "$REFRESH_NOW" "$mode" 2>/dev/null
    fi
}

print_menu() {
    selection=$1
    printf '\n当前刷新率：%s Hz，当前模式：%s\n' "$REFRESH_NOW" "$CURRENT_MODE"
    printf '音量上/下：移动选项，电源键：确认\n'
    i=1
    while [ "$i" -le "$MENU_COUNT" ]; do
        mode=$(menu_mode "$i")
        label=$(menu_label "$i")
        if [ "$i" = "$selection" ]; then
            marker='>'
        else
            marker=' '
        fi
        target=
        case "$mode" in
            2.5|2|1.5|stock|360) target=$(preview_target "$mode") ;;
        esac
        if [ -n "$target" ]; then
            printf '%s %s) %s  (目标 raw %s)\n' "$marker" "$i" "$label" "$target"
        else
            printf '%s %s) %s\n' "$marker" "$i" "$label"
        fi
        i=$((i + 1))
    done
}

echo 'PLF110 触控采样率模块'
echo '===================='
echo '感谢慕容提供诊断思路'
if [ -r "$STATE_DIR/status" ]; then
    cat "$STATE_DIR/status"
else
    echo '运行状态：未发现状态文件'
fi

if ! command -v "$GETEVENT" >/dev/null 2>&1; then
    echo "找不到 $GETEVENT，无法读取音量键/电源键。"
    exit 1
fi

case "$CURRENT_MODE" in
    2.5) selection=1 ;;
    2) selection=2 ;;
    1.5) selection=3 ;;
    stock) selection=4 ;;
    360) selection=5 ;;
    *) selection=1 ;;
esac

print_menu "$selection"
while :; do
    event=$("$GETEVENT" -lq -c 1 2>/dev/null) || event=
    case "$event" in
        *KEY_VOLUMEUP*DOWN*)
            selection=$((selection - 1))
            [ "$selection" -lt 1 ] && selection=$MENU_COUNT
            print_menu "$selection"
            ;;
        *KEY_VOLUMEDOWN*DOWN*)
            selection=$((selection + 1))
            [ "$selection" -gt "$MENU_COUNT" ] && selection=1
            print_menu "$selection"
            ;;
        *KEY_POWER*DOWN*)
            break
            ;;
        '')
            sleep 0.2
            ;;
    esac
done

mode=$(menu_mode "$selection")
case "$mode" in
    diag)
        echo
        echo '正在打包诊断包……'
        if [ -x "$DIAG" ]; then
            "$DIAG"
        elif [ -r "$DIAG" ]; then
            /system/bin/sh "$DIAG"
        else
            echo "诊断失败：找不到采集脚本 $DIAG"
        fi
        ;;
    exit)
        echo '已退出。'
        ;;
    *)
        mkdir -p "$STATE_DIR" 2>/dev/null
        tmp="$MODE_FILE.tmp.$$"
        if printf '%s\n' "$mode" > "$tmp" 2>/dev/null && mv -f "$tmp" "$MODE_FILE" 2>/dev/null; then
            printf '\n已切换为：%s\n' "$(menu_label "$selection")"
            printf '模式文件：%s\n' "$MODE_FILE"
            printf '守护进程会在下一次轮询时应用。\n'
            wait_seconds=${TRS_ACTION_WAIT:-4}
            case "$wait_seconds" in
                ''|*[!0-9]*) wait_seconds=4 ;;
            esac
            [ "$wait_seconds" -gt 0 ] && sleep "$wait_seconds"
            if [ -r "$STATE_DIR/status" ]; then
                cat "$STATE_DIR/status"
            fi
        else
            rm -f "$tmp"
            echo "写入模式文件失败：$MODE_FILE"
            exit 1
        fi
        ;;
esac
