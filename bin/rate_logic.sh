#!/system/bin/sh

# Rate, configuration and app-list helpers shared by the daemon and tests.
# Sourcing this file performs no I/O and starts no processes.

is_uint() {
    case "$1" in
        ''|*[!0-9]*) return 1 ;;
    esac
    return 0
}

normalize_uint() {
    value=$1
    while [ "${#value}" -gt 1 ] && [ "${value#0}" != "$value" ]; do
        value=${value#0}
    done
    printf '%s\n' "$value"
}

is_positive_number() {
    case "$1" in
        ''|*[!0-9.]*|*.*.*) return 1 ;;
        *[1-9]*) return 0 ;;
    esac
    return 1
}

parse_rate_output() {
    rate_line=${1##*'
'}
    RATE_VALUE=
    while [ -n "$rate_line" ]; do
        rate_digit=${rate_line%"${rate_line#?}"}
        rate_line=${rate_line#?}
        case "$rate_digit" in
            [0-9]) RATE_VALUE=$RATE_VALUE$rate_digit ;;
        esac
    done
    [ -n "$RATE_VALUE" ]
}

parse_display_record() {
    display_line=$1
    display_render=
    display_state=UNKNOWN

    case "$display_line" in
        *', state '*)
            display_state=${display_line#*', state '}
            display_state=${display_state%%,*}
            case "$display_state" in
                ''|*[!A-Z_]*) display_state=UNKNOWN ;;
            esac
            ;;
    esac
    case "$display_line" in
        *'renderFrameRate '*)
            display_render=${display_line#*'renderFrameRate '}
            display_render=${display_render%%,*}
            ;;
        *) return 1 ;;
    esac
    case "$display_render" in
        ''|*[!0-9.]*) return 1 ;;
    esac

    display_integer=${display_render%%.*}
    [ -n "$display_integer" ] || return 1
    display_digit=0
    case "$display_render" in
        *.*)
            display_fraction=${display_render#*.}
            case "$display_fraction" in
                *[!0-9]*) return 1 ;;
            esac
            display_digit=${display_fraction%"${display_fraction#?}"}
            ;;
    esac

    display_integer=$(normalize_uint "$display_integer")
    REFRESH=$((display_integer))
    if [ "${display_digit:-0}" -ge 5 ]; then
        REFRESH=$((REFRESH + 1))
    fi
    SCREEN_STATE=$display_state
    return 0
}

target_from_map() {
    refresh=$1
    for pair in $RATE_MAP; do
        case "$pair" in
            *:*) ;;
            *) continue ;;
        esac
        key=${pair%%:*}
        value=${pair#*:}
        is_uint "$key" || continue
        is_uint "$value" || continue
        key=$(normalize_uint "$key")
        value=$(normalize_uint "$value")
        [ "$key" = "$refresh" ] || continue
        for supported in $SUPPORTED_RATES; do
            if [ "$value" -eq "$supported" ]; then
                printf '%s\n' "$value"
                return 0
            fi
        done
    done
    return 1
}

choose_closest() {
    wanted=$1
    best=

    case "$FALLBACK" in
        floor)
            for rate in $SUPPORTED_RATES; do
                if [ "$rate" -le "$wanted" ]; then
                    if [ -z "$best" ] || [ "$rate" -gt "$best" ]; then
                        best=$rate
                    fi
                fi
            done
            ;;
        ceil)
            for rate in $SUPPORTED_RATES; do
                if [ "$rate" -ge "$wanted" ]; then
                    if [ -z "$best" ] || [ "$rate" -lt "$best" ]; then
                        best=$rate
                    fi
                fi
            done
            ;;
        *)
            best_delta=
            for rate in $SUPPORTED_RATES; do
                delta=$((rate - wanted))
                [ "$delta" -lt 0 ] && delta=$((-delta))
                if [ -z "$best" ] || [ "$delta" -lt "$best_delta" ]; then
                    best=$rate
                    best_delta=$delta
                elif [ "$delta" -eq "$best_delta" ] && [ "$rate" -gt "$best" ]; then
                    best=$rate
                fi
            done
            ;;
    esac

    [ -n "$best" ] || best=$wanted
    printf '%s\n' "$best"
}

target_for_refresh() {
    refresh=$1
    mapped=$(target_from_map "$refresh" 2>/dev/null) || mapped=
    if [ -n "$mapped" ]; then
        printf '%s\n' "$mapped"
        return 0
    fi

    if [ "$SCALE_DEN" -le 0 ]; then
        printf '0\n'
        return 0
    fi

    wanted=$((refresh * SCALE_NUM / SCALE_DEN))
    choose_closest "$wanted"
}

target_for_mode() {
    refresh=$1
    mode=$2
    case "$mode" in
        2.5)
            target_for_refresh "$refresh"
            ;;
        2)
            choose_closest "$((refresh * 2))"
            ;;
        1.5)
            choose_closest "$((refresh * 3 / 2))"
            ;;
        360)
            printf '360\n'
            ;;
        stock)
            printf '%s\n' "${RESTORE_RATE:-0}"
            ;;
        *)
            target_for_refresh "$refresh"
            ;;
    esac
}

read_mode() {
    MODE=2.5
    if [ -r "${MODE_FILE:-}" ]; then
        mode_value=
        IFS= read -r mode_value < "$MODE_FILE" || mode_value=
        case "$mode_value" in
            2.5|2|1.5|stock|360) MODE=$mode_value ;;
        esac
    fi
}

effective_for_target() {
    refresh=$1
    rate=$2
    for pair in ${EFFECTIVE_RATE_MAP:-}; do
        case "$pair" in
            *:*:*) ;;
            *) continue ;;
        esac
        key=${pair%%:*}
        rest=${pair#*:}
        node_rate=${rest%%:*}
        effective_rate=${rest#*:}
        if [ "$key" = "$refresh" ] && [ "$node_rate" = "$rate" ]; then
            printf '%s\n' "$effective_rate"
            return 0
        fi
    done
    printf '%s\n' "$rate"
}
