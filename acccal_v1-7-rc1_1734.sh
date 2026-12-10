#!/system/bin/sh
# acccal Installer v1-7-rc1 (1734 - Zero-Daemon Universal ACC Hook) | Credit: Created by Google Gemini
if [ "$(id -u)" -ne 0 ]; then
    echo "INSTALL FAILED: Run this script as root (type 'su' first)."
    exit 1
fi

ACC_BIN=""
if command -v acc >/dev/null 2>&1; then
    ACC_BIN="$(command -v acc)"
elif [ -x /dev/.vr25/acc/acc ]; then
    ACC_BIN="/dev/.vr25/acc/acc"
fi

if [ -z "$ACC_BIN" ] || [ ! -d /data/adb/vr25/acc-data ]; then
    echo "INSTALL FAILED: Advanced Charging Controller (ACC) is not installed or has not initialized yet."
    exit 1
fi

ACC_VER=$("$ACC_BIN" -v 2>/dev/null | head -n 1)
echo "INFO: Detected ACC (${ACC_VER:-unknown version})."

mkdir -p /data/adb/vr25/acc-data /data/adb/vr25/bin || {
    echo "INSTALL FAILED: Cannot create /data/adb/vr25 directories."
    exit 1
}

# Backup ACC config.txt once before making any edits
if [ -f /data/adb/vr25/acc-data/config.txt ] && [ ! -f /data/adb/vr25/acc-data/config.txt.bak ]; then
    cp -f /data/adb/vr25/acc-data/config.txt /data/adb/vr25/acc-data/config.txt.bak || {
        echo "INSTALL FAILED: Could not back up /data/adb/vr25/acc-data/config.txt."
        exit 1
    }
    echo "INFO: Backed up config.txt to /data/adb/vr25/acc-data/config.txt.bak."
fi

if [ ! -f /data/adb/vr25/acc-data/cal.conf ]; then
cat << 'EOF' > /data/adb/vr25/acc-data/cal.conf
ENABLED=1
HOOK_MODE=auto
MODE=cycle
CYCLE_INTERVAL=25
CAL_DAY=01
DAY_INTERVAL=30
FALLBACK_DAYS=45
MAX_CAP=60
NOTIFY_CAP=0
MAX_TEMP=0
EOF
    echo "INFO: Created default configuration (/data/adb/vr25/acc-data/cal.conf)."
else
    grep -q '^ENABLED=' /data/adb/vr25/acc-data/cal.conf || echo "ENABLED=1" >> /data/adb/vr25/acc-data/cal.conf
    grep -q '^HOOK_MODE=' /data/adb/vr25/acc-data/cal.conf || echo "HOOK_MODE=auto" >> /data/adb/vr25/acc-data/cal.conf
    grep -q '^DAY_INTERVAL=' /data/adb/vr25/acc-data/cal.conf || echo "DAY_INTERVAL=30" >> /data/adb/vr25/acc-data/cal.conf
    grep -q '^FALLBACK_DAYS=' /data/adb/vr25/acc-data/cal.conf || echo "FALLBACK_DAYS=45" >> /data/adb/vr25/acc-data/cal.conf
    grep -q '^MAX_CAP=' /data/adb/vr25/acc-data/cal.conf || echo "MAX_CAP=60" >> /data/adb/vr25/acc-data/cal.conf
    grep -q '^NOTIFY_CAP=' /data/adb/vr25/acc-data/cal.conf || echo "NOTIFY_CAP=0" >> /data/adb/vr25/acc-data/cal.conf
    grep -q '^MAX_TEMP=' /data/adb/vr25/acc-data/cal.conf || echo "MAX_TEMP=0" >> /data/adb/vr25/acc-data/cal.conf
    echo "INFO: Preserved existing configuration (/data/adb/vr25/acc-data/cal.conf)."
fi

# Boot symlink script ONLY (exits immediately — 0 background processes)
cat << 'EOF' > /data/adb/service.d/acc_monthly_cal.sh
#!/system/bin/sh
# ACC Auto-Calibration Boot Symlink & Hook Guard (0 Background Processes)
# Version: v1-7-rc1 (1734)
# Credit: Created by Google Gemini

(
    _W=0
    while { [ ! -x /dev/.vr25/acc/acc ] || [ ! -f /data/adb/vr25/acc-data/config.txt ]; } && [ "$_W" -lt 30 ]; do
        sleep 1
        _W=$((_W + 1))
    done

    ACC_PATH=$(command -v acc 2>/dev/null)
ACC_DIR=""
[ -n "$ACC_PATH" ] && ACC_DIR=$(dirname "$ACC_PATH")
    for D in "$ACC_DIR" /debug_ramdisk /sbin /data/adb/ksu/bin /data/adb/ap/bin /data/adb/magisk; do
        [ -n "$D" ] && [ -w "$D" ] && ln -sf /data/adb/vr25/bin/acccal "$D/acccal"
    done

    [ -x /data/adb/vr25/bin/acccal ] && /data/adb/vr25/bin/acccal ensure-hook
) >/dev/null 2>&1 &
exit 0
EOF


cat << 'EOF' > /data/adb/vr25/bin/acccal
#!/system/bin/sh
# ACC Auto-Calibration CLI & Zero-Daemon Hook Manager (acccal)
# Version: v1-7-rc1 (1734)
# Credit: Created by Google Gemini

VERSION="v1-7-rc1 (1734)"
CREDIT="Created by Google Gemini"

DATA_DIR="/data/adb/vr25/acc-data"
ACC_CONF="$DATA_DIR/config.txt"
CONF="$DATA_DIR/cal.conf"
PID_FILE="$DATA_DIR/cal.pid"
LOG_FILE="$DATA_DIR/cal.log"
SCRIPT="/data/adb/service.d/acc_monthly_cal.sh"
LEGACY_PLUGIN="$DATA_DIR/plugins/acccal.sh"
STATE_MONTH="$DATA_DIR/last_cal_month"
STATE_CYCLE="$DATA_DIR/last_cal_cycle"
STATE_FALLBACK="$DATA_DIR/last_fallback_ts"
STATE_COOLDOWN="$DATA_DIR/last_attempt_ts"
STATE_NOTIF="$DATA_DIR/last_notif_ts"
STATE_VERIFY="$DATA_DIR/cal_verify_pending"
HOOK_CMD="/data/adb/vr25/bin/acccal plugcheck"
EDGE_CMD="/data/adb/vr25/bin/acccal edgecheck"

[ -f "$CONF" ] && . "$CONF"
ENABLED=${ENABLED:-1}
MODE=${MODE:-cycle}
CYCLE_INTERVAL=${CYCLE_INTERVAL:-25}
CAL_DAY=${CAL_DAY:-01}
DAY_INTERVAL=${DAY_INTERVAL:-30}
MAX_CAP=${MAX_CAP:-60}
NOTIFY_CAP=${NOTIFY_CAP:-0}
HOOK_MODE=${HOOK_MODE:-auto}
FALLBACK_DAYS=${FALLBACK_DAYS:-45}
MAX_TEMP=${MAX_TEMP:-0}

save_conf() {
    mkdir -p "$DATA_DIR" || return 1
    cat << EOC > "${CONF}.tmp" && mv -f "${CONF}.tmp" "$CONF" || { rm -f "${CONF}.tmp"; return 1; }
ENABLED=$ENABLED
HOOK_MODE=$HOOK_MODE
MODE=$MODE
CYCLE_INTERVAL=$CYCLE_INTERVAL
CAL_DAY=$CAL_DAY
DAY_INTERVAL=$DAY_INTERVAL
FALLBACK_DAYS=$FALLBACK_DAYS
MAX_CAP=$MAX_CAP
NOTIFY_CAP=$NOTIFY_CAP
MAX_TEMP=$MAX_TEMP
EOC
}

log_event() {
    mkdir -p "$DATA_DIR"
    echo "$(date '+%Y-%m-%d %H:%M:%S') | $1" >> "$LOG_FILE"
    if [ -f "$LOG_FILE" ] && [ "$(wc -l < "$LOG_FILE" 2>/dev/null || echo 0)" -gt 250 ]; then
        tail -n 200 "$LOG_FILE" > "${LOG_FILE}.tmp" && mv "${LOG_FILE}.tmp" "$LOG_FILE"
    fi
}

get_cycle_count() {
    for P in /sys/class/power_supply/battery/cycle_count \
             /sys/class/power_supply/bms/cycle_count \
             /sys/class/power_supply/battery/cycle_counts; do
        if [ -r "$P" ]; then
            VAL=$(cat "$P" 2>/dev/null)
            case "$VAL" in
                ''|*[!0-9]*) ;;
                *) echo "$VAL"; return 0 ;;
            esac
        fi
    done
    return 1
}

get_batt_temp_tenths() {
    RAW_T=""
    for TP in /sys/class/power_supply/battery/temp /sys/class/power_supply/bms/temp; do
        if [ -f "$TP" ]; then
            RAW_T=$(cat "$TP" 2>/dev/null)
            case "$RAW_T" in
                ''|*[!0-9-]*) RAW_T="" ;;
                *) break ;;
            esac
        fi
    done
    case "$RAW_T" in
        -[0-9]*) echo 0; return 0 ;;
        ''|*[!0-9]*) return 1 ;;
    esac
    if [ "$RAW_T" -gt 1000 ]; then
        echo $((RAW_T / 100))
    elif [ "$RAW_T" -ge 100 ]; then
        echo "$RAW_T"
    else
        echo $((RAW_T * 10))
    fi
}

stop_old_daemons() {
    if [ -f "$PID_FILE" ]; then
        OLD_PID=$(cat "$PID_FILE" 2>/dev/null)
        if [ -n "$OLD_PID" ] && kill -0 "$OLD_PID" 2>/dev/null; then
            if grep -qaE "acccal|acc_monthly_cal" "/proc/$OLD_PID/cmdline" 2>/dev/null; then
                kill "$OLD_PID" 2>/dev/null
            fi
        fi
        rm -f "$PID_FILE"
    fi
}

detect_hook_type() {
    [ "$HOOK_MODE" = "pause" ] && echo "runCmdOnPause" && return
    if [ -f "$ACC_CONF" ]; then
        echo "loop"
    else
        echo "none"
    fi
}

is_hook_active() {
    [ ! -f "$ACC_CONF" ] && return 1
    grep -Eq "^[[:space:]]*:[[:space:]]*.*$EDGE_CMD|^[[:space:]]*(loopCmd|runCmdOnPause)=.*$HOOK_CMD" "$ACC_CONF"

}

get_active_hook() {
    if [ -f "$ACC_CONF" ]; then
        if grep -Eq "^[[:space:]]*:[[:space:]]*.*$EDGE_CMD" "$ACC_CONF"; then
            echo "loop" && return
        elif grep -Eq "^[[:space:]]*runCmdOnPause=.*$HOOK_CMD" "$ACC_CONF"; then
            echo "runCmdOnPause" && return
        elif grep -Eq "^[[:space:]]*loopCmd=.*$HOOK_CMD" "$ACC_CONF"; then
            echo "loopCmd" && return
        fi
    fi
    echo "none"
}

remove_hook() {
    rm -f "$LEGACY_PLUGIN" /dev/.acccal_plug_state /dev/.acccal_low_sent /dev/.acccal_temp_deferred /dev/.acccal_force_pending "$DATA_DIR/force_defer_baseline"
    rmdir "$DATA_DIR/plugins" 2>/dev/null
    [ ! -f "$ACC_CONF" ] && return 0
    sed -i "s|^\([[:space:]]*apply_on_plug=.*\)$HOOK_CMD[[:space:]]*;[[:space:]]*|\1|; s|^\([[:space:]]*apply_on_plug=.*\);[[:space:]]*$HOOK_CMD|\1|; s|^\([[:space:]]*apply_on_plug=\)['\"]*$HOOK_CMD['\"]*[[:space:]]*$||" "$ACC_CONF"
    sed -i "\|^[[:space:]]*:[[:space:]]*.*$EDGE_CMD|d" "$ACC_CONF"
    sed -i "s|'$HOOK_CMD' *||g; s|\"$HOOK_CMD\" *||g; s| *; *$HOOK_CMD||g; s|$HOOK_CMD *; *||g; s|$HOOK_CMD||g" "$ACC_CONF"
    sed -i "s|^\([[:space:]]*\)runCmdOnPause='\([^']*\); *'|\1runCmdOnPause='\2'|; s|^\([[:space:]]*\)runCmdOnPause=\"\([^\"]*\); *\"|\1runCmdOnPause=\"\2\"|" "$ACC_CONF"
    sed -i '/^[[:space:]]*runCmdOnPause=([[:space:]]*)$/d' "$ACC_CONF"
    sed -i '/^[[:space:]]*runCmdOnPause=([[:space:]]*$/{N;/^[[:space:]]*runCmdOnPause=([[:space:]]*\n[[:space:]]*)$/d;}' "$ACC_CONF"
    sed -i '/^[[:space:]]*loopCmd=([[:space:]]*)$/d' "$ACC_CONF"
    sed -i '/^[[:space:]]*loopCmd=([[:space:]]*$/{N;/^[[:space:]]*loopCmd=([[:space:]]*\n[[:space:]]*)$/d;}' "$ACC_CONF"
    touch "$ACC_CONF"
    ! is_hook_active
}

register_hook() {
    is_hook_active && return 0
    [ ! -f "$ACC_CONF" ] && return 1
    HTYPE=$(detect_hook_type)
    if [ "$HTYPE" = "loop" ]; then
        echo ": \$($EDGE_CMD)" >> "$ACC_CONF"
        touch "$ACC_CONF"
    elif [ "$HTYPE" = "runCmdOnPause" ]; then
        if grep -q '^[[:space:]]*runCmdOnPause=(' "$ACC_CONF"; then
            if grep -q '^[[:space:]]*runCmdOnPause=([[:space:]]*)' "$ACC_CONF"; then
                sed -i "s|^[[:space:]]*runCmdOnPause=([[:space:]]*)|runCmdOnPause=('$HOOK_CMD')|" "$ACC_CONF"
            elif grep -q '^[[:space:]]*runCmdOnPause=([^)]*)' "$ACC_CONF"; then
                sed -i "s|^\([[:space:]]*runCmdOnPause=([^)]*\))|\1 '$HOOK_CMD')|" "$ACC_CONF"
            else
                sed -i "/^[[:space:]]*runCmdOnPause=(/,/^[[:space:]]*)/ s|^[[:space:]]*)|  '$HOOK_CMD'\n)|" "$ACC_CONF"
            fi
        elif grep -q '^[[:space:]]*runCmdOnPause=' "$ACC_CONF"; then
            CUR_VAL=$(grep '^[[:space:]]*runCmdOnPause=' "$ACC_CONF" | head -n 1 | sed "s/^[[:space:]]*runCmdOnPause=//; s/[[:space:]]*#.*$//; s/^['\"]//; s/['\"]$//")
            if [ -n "$CUR_VAL" ]; then
                NEW_VAL="$CUR_VAL; $HOOK_CMD"
            else
                NEW_VAL="$HOOK_CMD"
            fi
            ESC_VAL=$(printf '%s' "$NEW_VAL" | sed 's/[\\&|]/\\&/g')
            sed -i "s|^[[:space:]]*runCmdOnPause=.*|runCmdOnPause='$ESC_VAL'|" "$ACC_CONF"
        else
            echo "runCmdOnPause=('$HOOK_CMD')" >> "$ACC_CONF"
        fi
        touch "$ACC_CONF"
    else
        return 1
    fi
    is_hook_active
}

is_clock_valid() {
    CUR_YEAR=$(date +%Y 2>/dev/null)
    [ "${CUR_YEAR:-0}" -ge 2026 ]
}

is_on_cooldown() {
    NOW_TS=$(date +%s)
    LAST_ATTEMPT=$(cat "$STATE_COOLDOWN" 2>/dev/null || echo 0)
    case "$LAST_ATTEMPT" in
        ''|*[!0-9]*) LAST_ATTEMPT=0 ;;
    esac
        [ "$NOW_TS" -ge "$LAST_ATTEMPT" ] && [ $((NOW_TS - LAST_ATTEMPT)) -lt 43200 ]

}

is_charging() {
    STATUS=$(cat /sys/class/power_supply/battery/status 2>/dev/null)
    [ "$STATUS" = "Charging" ] || [ "$STATUS" = "Full" ] && return 0
    for _ON in /sys/class/power_supply/usb/online /sys/class/power_supply/ac/online /sys/class/power_supply/wireless/online; do
        [ "$(cat "$_ON" 2>/dev/null)" = "1" ] && return 0
    done
    return 1
}

post_notif() {
    CAP_VAL="$1"
    su 2000 -c "cmd notification post -S bigtext -t 'ACC Battery Calibration' 'acccal_alert' 'Battery at ${CAP_VAL}%. Monthly calibration is due—plug in charger when convenient.'" >/dev/null 2>&1 || \
    su -lp 2000 -c "cmd notification post -S bigtext -t 'ACC Battery Calibration' 'acccal_alert' 'Battery at ${CAP_VAL}%. Monthly calibration is due—plug in charger when convenient.'" >/dev/null 2>&1 || \
    cmd notification post -S bigtext -t 'ACC Battery Calibration' 'acccal_alert' "Battery at ${CAP_VAL}%. Monthly calibration is due—plug in charger when convenient." >/dev/null 2>&1 || return 1
}

send_notify() {
    CUR_CAP=$(cat /sys/class/power_supply/battery/capacity 2>/dev/null)
    [ -z "$CUR_CAP" ] && CUR_CAP=0
    if [ "${NOTIFY_CAP:-15}" -gt 0 ] && [ "$CUR_CAP" -le "${NOTIFY_CAP:-15}" ]; then
        if [ ! -f "$STATE_NOTIF" ]; then
            if post_notif "$CUR_CAP"; then
                touch /dev/.acccal_low_sent
                date +%s > "$STATE_NOTIF"
                log_event "Notification sent (Battery at ${CUR_CAP}% <= ${NOTIFY_CAP}%)."
            else
                log_event "WARN: Failed to post notification (Battery at ${CUR_CAP}%)."
            fi
        fi
    fi
}

run_cal() {
    [ "${1:-0}" != "1" ] && send_notify
    is_charging || return 1
      if [ "${MAX_TEMP:-0}" -gt 0 ]; then
      CUR_T10=$(get_batt_temp_tenths)
      case "$CUR_T10" in
          ''|*[!0-9]*)
              touch /dev/.acccal_temp_deferred
              log_event "Deferred calibration: Battery temp unreadable while MAX_TEMP=${MAX_TEMP}C."
              return 1
              ;;
          *)
              if [ "$CUR_T10" -gt $((MAX_TEMP * 10)) ]; then
                  touch /dev/.acccal_temp_deferred
                  log_event "Deferred calibration: Battery temp $((CUR_T10 / 10)).$((CUR_T10 % 10))C > ${MAX_TEMP}C limit."
                  return 1
              fi
              ;;
      esac
  fi
    _HT=$(get_active_hook); [ "$_HT" = "none" ] && _HT=$(detect_hook_type)

    if [ "${2:-0}" != "1" ] && { [ "$_HT" = "loopCmd" ] || [ "$_HT" = "loop" ]; }; then
        CUR_CAP=$(cat /sys/class/power_supply/battery/capacity 2>/dev/null)
        case "$CUR_CAP" in
            ''|*[!0-9]*) ;;
            *) [ "$CUR_CAP" -gt "${MAX_CAP:-60}" ] && return 1 ;;
        esac
    fi
        if command -v acc >/dev/null 2>&1; then
        acc -f 100 -a >/dev/null 2>&1 && { rm -f "$STATE_NOTIF" /dev/.acccal_temp_deferred; date +%s > "$STATE_COOLDOWN"; date +%s > "$STATE_VERIFY"; return 0; }
        log_event "ERROR: 'acc -f 100 -a' returned an error."
        return 1
    elif [ -x /dev/.vr25/acc/acc ]; then
        /dev/.vr25/acc/acc -f 100 -a >/dev/null 2>&1 && { rm -f "$STATE_NOTIF" /dev/.acccal_temp_deferred; date +%s > "$STATE_COOLDOWN"; date +%s > "$STATE_VERIFY"; return 0; }
        log_event "ERROR: '/dev/.vr25/acc/acc -f 100 -a' returned an error."
        return 1
    else
        log_event "ERROR: acc binary not found during check."
        return 1
    fi
}

check_elapsed_days() {
    REQ_DAYS="$1"
    LABEL="$2"
    SILENT_NOTIFY="${3:-0}"
    NOW_TS=$(date +%s)
    LAST_TS=$(cat "$STATE_FALLBACK" 2>/dev/null || echo 0)
    case "$LAST_TS" in
        ''|*[!0-9]*) LAST_TS=0 ;;
    esac
    [ "$LAST_TS" -eq 0 ] && { echo "$NOW_TS" > "$STATE_FALLBACK"; return 1; }
    ELAPSED=$((NOW_TS - LAST_TS))
    TARGET_SEC=$((REQ_DAYS * 86400))
    if [ "$ELAPSED" -ge "$TARGET_SEC" ]; then
        if run_cal "$SILENT_NOTIFY"; then
            echo "$NOW_TS" > "$STATE_FALLBACK"
            CUR_C=$(get_cycle_count)
            [ -n "$CUR_C" ] && echo "$CUR_C" > "$STATE_CYCLE"
            date +%Y-%m > "$STATE_MONTH"
            log_event "$LABEL: 100% calibration activated (Every ${REQ_DAYS}d, Cycle ${CUR_C:-N/A})"
            return 0
        fi
    fi
    return 1
}

run_edgecheck() {
    [ "${ENABLED:-1}" != "1" ] && exit 0
    if is_charging; then
        _STAT="Plugged"
    else
        _STAT="Unplugged"
    fi
    _PREV=$(cat /dev/.acccal_plug_state 2>/dev/null)
    if [ "$_STAT" != "$_PREV" ]; then
        echo "$_STAT" > /dev/.acccal_plug_state
        if [ "$_STAT" = "Plugged" ]; then
            rm -f /dev/.acccal_low_sent
            run_plugcheck 1
        else
            rm -f /dev/.acccal_temp_deferred
        fi
    elif [ "$_STAT" = "Plugged" ]; then
        if [ -f /dev/.acccal_force_pending ] || [ -f /dev/.acccal_temp_deferred ] || [ -f "$STATE_VERIFY" ]; then
            run_plugcheck 1
        fi
    else
        if [ -f "$STATE_VERIFY" ]; then
            _VTS=$(cat "$STATE_VERIFY" 2>/dev/null || echo 0)
            _NOW=$(date +%s)
            if [ $((_NOW - _VTS)) -gt 86400 ]; then
                rm -f "$STATE_VERIFY" "$DATA_DIR/force_defer_baseline"
                log_event "WARN: 100% calibration verification expired without reaching 99%."
            fi
        fi
        if [ "${NOTIFY_CAP:-0}" -gt 0 ]; then
            _CAP=$(cat /sys/class/power_supply/battery/capacity 2>/dev/null)
            case "$_CAP" in
                ''|*[!0-9]*) ;;
                *)
                    if [ "$_CAP" -le "$NOTIFY_CAP" ] && [ ! -f /dev/.acccal_low_sent ]; then
                        run_plugcheck
                    fi
                    ;;
            esac
        fi
    fi
}

run_plugcheck() {
    [ "${ENABLED:-1}" != "1" ] && exit 0
    SILENT_PLUG="${1:-0}"
    if ! mkdir /dev/.acccal_lock 2>/dev/null; then
        _L_AGE=$(( $(date +%s) - $(date -r /dev/.acccal_lock +%s 2>/dev/null || echo 0) ))
        if [ "$_L_AGE" -gt 60 ]; then
            rmdir /dev/.acccal_lock 2>/dev/null
            mkdir /dev/.acccal_lock 2>/dev/null || exit 0
        else
            exit 0
        fi
    fi
    trap 'rmdir /dev/.acccal_lock 2>/dev/null' EXIT INT TERM
    if is_charging && [ -f /dev/.acccal_force_pending ]; then
        if run_cal 1 1; then
            rm -f /dev/.acccal_force_pending
        elif [ ! -f /dev/.acccal_temp_deferred ]; then
            rm -f /dev/.acccal_force_pending "$DATA_DIR/force_defer_baseline"
        fi
        exit 0
    fi
            if [ -f "$STATE_VERIFY" ]; then
        CUR_CAP=$(cat /sys/class/power_supply/battery/capacity 2>/dev/null)
        _VTS=$(cat "$STATE_VERIFY" 2>/dev/null || echo 0)
        _NOW=$(date +%s)
        if [ $((_NOW - _VTS)) -gt 86400 ]; then
            rm -f "$STATE_VERIFY" "$DATA_DIR/force_defer_baseline"
            log_event "WARN: 100% calibration verification expired without reaching 99%."
        else
            case "$CUR_CAP" in
                ''|*[!0-9]*) ;;
                *)
                    if [ "$CUR_CAP" -ge 99 ]; then
                        rm -f "$STATE_VERIFY"
                        if [ -f "$DATA_DIR/force_defer_baseline" ]; then
                            rm -f "$DATA_DIR/force_defer_baseline"
                            CUR_C=$(get_cycle_count)
                            [ -n "$CUR_C" ] && echo "$CUR_C" > "$STATE_CYCLE"
                            date +%Y-%m > "$STATE_MONTH"
                            date +%s > "$STATE_FALLBACK"
                            log_event "Verified: Deferred --force calibration completed (${CUR_CAP}%); baselines updated."
                        else
                            log_event "Verified: 100% calibration completed (${CUR_CAP}%)."
                        fi
                    fi
                    ;;
            esac
        fi
    fi
    is_clock_valid || exit 0
    if is_charging; then
        is_on_cooldown && exit 0
    fi
    if [ "$MODE" = "days" ]; then
        check_elapsed_days "${DAY_INTERVAL:-30}" "Days trigger" "$SILENT_PLUG"

    elif [ "$MODE" = "cycle" ]; then
        CUR_CYCLE=$(get_cycle_count)
                case "$CUR_CYCLE" in
            ''|*[!0-9]*)
                if [ "${FALLBACK_DAYS:-45}" -gt 0 ]; then
                    log_event "WARN: cycle_count unreadable; checking ${FALLBACK_DAYS}-day fallback timer."
                    check_elapsed_days "$FALLBACK_DAYS" "Fallback" "$SILENT_PLUG"
                else
                    log_event "WARN: cycle_count unreadable and fallbackdays=0 (disabled)."
                fi
                ;;
            *)
                if [ ! -f "$STATE_CYCLE" ]; then
                    echo "$CUR_CYCLE" > "$STATE_CYCLE"
                    log_event "Initialized cycle baseline at $CUR_CYCLE"
                else
                    LAST_CYCLE=$(cat "$STATE_CYCLE" 2>/dev/null)
                    case "$LAST_CYCLE" in
                        ''|*[!0-9]*) echo "$CUR_CYCLE" > "$STATE_CYCLE" ;;
                        *)
                            if [ "$CUR_CYCLE" -lt "$LAST_CYCLE" ]; then
                                echo "$CUR_CYCLE" > "$STATE_CYCLE"
                                log_event "WARN: cycle_count reset detected ($LAST_CYCLE -> $CUR_CYCLE); re-baselined."
                            else
                                DIFF=$((CUR_CYCLE - LAST_CYCLE))
                                if [ "$DIFF" -ge "$CYCLE_INTERVAL" ]; then
                                    if run_cal "$SILENT_PLUG"; then
                                        echo "$CUR_CYCLE" > "$STATE_CYCLE"
                                        date +%s > "$STATE_FALLBACK"
                                        date +%Y-%m > "$STATE_MONTH"
                                        log_event "Hook trigger: 100% calibration activated (Cycle $CUR_CYCLE, +$DIFF cycles)"
                                    fi
                                else
                                if [ "${FALLBACK_DAYS:-45}" -gt 0 ]; then 
	check_elapsed_days "$FALLBACK_DAYS" "Stalled-cycle safety net" "$SILENT_PLUG"
                                fi
                            fi
                        fi
                        ;;
                    esac
                fi
                ;;
        esac
    elif [ "$MODE" = "monthly" ]; then
        CUR_DAY_RAW=$(date +%d)
        CUR_DAY_NUM=$(echo "$CUR_DAY_RAW" | sed 's/^0*//')
        CAL_DAY_NUM=$(echo "$CAL_DAY" | sed 's/^0*//')
        CUR_MONTH=$(date +%Y-%m)
        LAST_MONTH=$(cat "$STATE_MONTH" 2>/dev/null)
        if [ "${CUR_DAY_NUM:-0}" -ge "${CAL_DAY_NUM:-1}" ] && [ "$CUR_MONTH" != "$LAST_MONTH" ]; then
            if run_cal "$SILENT_PLUG"; then
                echo "$CUR_MONTH" > "$STATE_MONTH"
                date +%s > "$STATE_FALLBACK"
                CUR_C=$(get_cycle_count)
                [ -n "$CUR_C" ] && echo "$CUR_C" > "$STATE_CYCLE"
                log_event "Hook trigger: Monthly 100% calibration activated (Day $CUR_DAY_RAW, Target $CAL_DAY, Cycle ${CUR_C:-N/A})"
            fi
        fi
    fi
}

show_help() {
    echo "=========================================="
    echo "  acccal $VERSION - Command Help"
    echo "=========================================="
    echo "Usage: acccal [command] [argument]"
    echo ""
    echo "Commands:"
    echo "  status           Show active state, native hook, & cycle counts"
    echo "  log [clear]      View calibration history & error log (or clear)"
    echo "  hook <auto|pause> Switch between 'loop' (auto) and 'runCmdOnPause' (pause)"    
    echo "  maxcap <1-100> {requires 'loop' or 'loopCmd'} Only auto-calibrate when plugged in at/below % (100=off)"
    echo "  notifycap <0-50> {requires 'loop' or 'loopCmd'} Alert when unplugged at/below % & cal due (0=off)"
    echo "  days <n>         Calibrate every N days (e.g. acccal days 30)"
    echo "  cycle <n>        Calibrate every N battery cycles (e.g. acccal cycle 25)"
    echo "  monthly <1-28>   Calibrate on/after day DD of month (e.g. acccal monthly 01)"
    echo "  now [--force]     Force a one-time 100% calibration right now"
    echo "  testnotify       Send a test low-battery calibration notification now"
    echo "  plugcheck        Run schedule check immediately"
    echo "  maxtemp <0-60>   Defer calibration if battery temp exceeds C (0=off)"
    echo "  fallbackdays <n> Stalled-cycle safety net in days (0=off, default 45)"  
    echo "  on               Enable auto-calibration & attach native ACC hook"
    echo "  off              Pause auto-calibration & remove native ACC hook"
    echo "  about            Show script info, file paths, and credits"
    echo "  version          Show version code and AI credit"
    echo "  help             Show this help menu"
    echo "  uninstall [--all] Remove hook & script (--all to wipe config/logs)"
    echo "=========================================="
}

case "$1" in
    status)
        CUR_CYCLE=$(get_cycle_count)
        LAST_CYCLE=$(cat "$STATE_CYCLE" 2>/dev/null)
        HTYPE=$(get_active_hook)
        [ "$HTYPE" = "none" ] && HTYPE=$(detect_hook_type)
        echo "acccal $VERSION | $CREDIT"
        if [ "${ENABLED:-1}" = "1" ] && is_hook_active; then
            echo "Status: ACTIVE (Hooked into ACC '$HTYPE' | 0 background processes)"
        elif [ "${ENABLED:-1}" = "1" ]; then
            echo "Status: ENABLED (Hook missing — run 'acccal on' to attach)"
        else
            echo "Status: PAUSED (Run 'acccal on' to resume)"
        fi
        echo "Mode: $MODE | Days: ${DAY_INTERVAL}d | Cycle: $CYCLE_INTERVAL (Fallback: ${FALLBACK_DAYS}d) | Monthly Day: $CAL_DAY"
        if [ "$HTYPE" = "loopCmd" ] || [ "$HTYPE" = "loop" ]; then
            echo "Max Plug %: ${MAX_CAP}% | Low Alert %: ${NOTIFY_CAP}%"
        else
            echo "Max Plug %: Bypassed (ACC '$HTYPE' triggers at pause limit) | Low Alert %: ${NOTIFY_CAP}% (requires 'loop' or 'loopCmd')"
        fi
        echo "Current Battery Cycle: ${CUR_CYCLE:-N/A} | Last Calibrated Cycle: ${LAST_CYCLE:-None}"
            if [ "$MODE" = "cycle" ]; then
            case "$CUR_CYCLE:$LAST_CYCLE" in
                [0-9]*:[0-9]*)
                    _DONE=$((CUR_CYCLE - LAST_CYCLE))
                    [ "$_DONE" -lt 0 ] && _DONE=0
                    _REM=$((CYCLE_INTERVAL - _DONE))
                    if [ "$_REM" -le 0 ]; then
                        echo "Progress: $_DONE / $CYCLE_INTERVAL cycles (Due now)"
                    else
                        echo "Progress: $_DONE / $CYCLE_INTERVAL cycles ($_REM remaining)"
                    fi
                    ;;
                *)
                    echo "Progress: Awaiting cycle baseline"
                    ;;
            esac
        elif [ "$MODE" = "days" ]; then
            _LAST_TS=$(cat "$STATE_FALLBACK" 2>/dev/null || echo 0)
            case "$_LAST_TS" in
                ''|*[!0-9]*|0)
                    echo "Progress: Awaiting day timer start"
                    ;;
                *)
                    _DONE_D=$(( ($(date +%s) - _LAST_TS) / 86400 ))
                    [ "$_DONE_D" -lt 0 ] && _DONE_D=0
                    _REM_D=$((DAY_INTERVAL - _DONE_D))
                    if [ "$_REM_D" -le 0 ]; then
                        echo "Progress: $_DONE_D / $DAY_INTERVAL days (Due now)"
                    else
                        echo "Progress: $_DONE_D / $DAY_INTERVAL days ($_REM_D remaining)"
                    fi
                    ;;
            esac
        elif [ "$MODE" = "monthly" ]; then
            _LAST_M=$(cat "$STATE_MONTH" 2>/dev/null)
            _CUR_M=$(date +%Y-%m)
            if [ "$_CUR_M" = "$_LAST_M" ]; then
                echo "Progress: Completed for $_CUR_M (Next: day $CAL_DAY next month)"
            else
                echo "Progress: Scheduled on/after day $CAL_DAY of $_CUR_M"
            fi
        fi
        VERIFY_NOTE=""
        CUR_T10=$(get_batt_temp_tenths)
        [ -n "$CUR_T10" ] && CUR_TEMP="$((CUR_T10 / 10)).$((CUR_T10 % 10))" || CUR_TEMP=""
            
        [ -f "$STATE_VERIFY" ] && VERIFY_NOTE=" [Awaiting 100% completion]"
        echo "Max Temp: $([ "${MAX_TEMP:-0}" -eq 0 ] && echo "Off" || echo "${MAX_TEMP}C") (Now: ${CUR_TEMP:-N/A}C)${VERIFY_NOTE}"
        ;;
    log)
        if [ "$2" = "clear" ]; then
            rm -f "$LOG_FILE"
            echo "Calibration log cleared."
        elif [ -f "$LOG_FILE" ]; then
            echo "=== Calibration History Log ==="
            cat "$LOG_FILE"
        else
            echo "No calibration log entries yet."
        fi
        ;;
    about)
        echo "=========================================="
        echo "  acccal - ACC Auto-Calibration Manager"
        echo "=========================================="
        echo "Version : $VERSION"
        echo "Credit  : $CREDIT"
        echo "Target  : Rooted Android (Magisk / KernelSU / APatch)"
        echo "Trigger : Auto-detected ACC native hook (0 background processes)"
        echo ""
        echo "Files:"
        echo "- Boot    : $SCRIPT"
        echo "- Config  : $CONF"
        echo "- Log     : $LOG_FILE"
        echo "- CLI     : /data/adb/vr25/bin/acccal"
        echo "=========================================="
        ;;
    help|-h|--help)
        show_help
        ;;
    days)
        case "$2" in
            ''|*[!0-9]*) echo "Error: Provide a valid number of days > 0 (e.g. acccal days 30)" && exit 1 ;;
        esac
        CLEAN_DAYS=$(echo "$2" | sed 's/^0*//')
        [ "${CLEAN_DAYS:-0}" -le 0 ] && echo "Error: Provide a valid number of days > 0 (e.g. acccal days 30)" && exit 1
        MODE="days"
        DAY_INTERVAL="$CLEAN_DAYS"
        [ ! -f "$STATE_FALLBACK" ] && date +%s > "$STATE_FALLBACK"
        save_conf || { echo "Error: Failed to write $CONF."; exit 1; }
        echo "Set to trigger every $CLEAN_DAYS days."
        ;;
    cycle)
        case "$2" in
            ''|*[!0-9]*) echo "Error: Provide a valid number of cycles > 0 (e.g. acccal cycle 25)" && exit 1 ;;
        esac
        CLEAN_CYCLES=$(echo "$2" | sed 's/^0*//')
        [ "${CLEAN_CYCLES:-0}" -le 0 ] && echo "Error: Provide a valid number of cycles > 0 (e.g. acccal cycle 25)" && exit 1
        MODE="cycle"
        CYCLE_INTERVAL="$CLEAN_CYCLES"
        save_conf || { echo "Error: Failed to write $CONF."; exit 1; }
        echo "Set to trigger every $CLEAN_CYCLES cycles."
        ;;
    monthly)
        RAW_DAY="${2:-1}"
        case "$RAW_DAY" in
            ''|*[!0-9]*) echo "Error: Provide a valid day 1-28 (e.g. acccal monthly 01)" && exit 1 ;;
        esac
        CLEAN_DAY=$(echo "$RAW_DAY" | sed 's/^0*//')
        [ -z "$CLEAN_DAY" ] && CLEAN_DAY=0
        if [ "$CLEAN_DAY" -lt 1 ] || [ "$CLEAN_DAY" -gt 28 ]; then
            echo "Error: Choose a day between 1 and 28 so it triggers every month." && exit 1
        fi
        DAY=$(printf "%02d" "$CLEAN_DAY")
        MODE="monthly"
        CAL_DAY="$DAY"
        save_conf || { echo "Error: Failed to write $CONF."; exit 1; }
        echo "Set to trigger on or after day $DAY of each month."
        ;;
    hook)
        case "$2" in
            auto|pause)
                HOOK_MODE="$2"
                save_conf || { echo "Error: Failed to write $CONF."; exit 1; }
                remove_hook
                if [ "${ENABLED:-1}" = "1" ]; then
                    if register_hook; then
                        
                        echo "Hook mode set to '$HOOK_MODE' (Active hook: '$(detect_hook_type)')."
                    else
                        echo "WARN: Hook mode set to '$HOOK_MODE', but could not attach hook in $ACC_CONF."
                    fi
                else
                    echo "Hook mode saved as '$HOOK_MODE' (currently paused; run 'acccal on' to apply)."
                fi
                ;;
            *)
                echo "Error: Use 'acccal hook auto' (plugins/loopCmd) or 'acccal hook pause' (runCmdOnPause)." && exit 1
                ;;
        esac
        ;;
        maxcap)
        case "$2" in
            ''|*[!0-9]*) echo "Error: Provide a valid percentage 1-100 (e.g. acccal maxcap 60, or 100 to disable)" && exit 1 ;;
        esac
        CLEAN_CAP=$(echo "$2" | sed 's/^0*//')
        if [ "${CLEAN_CAP:-0}" -lt 1 ] || [ "${CLEAN_CAP:-0}" -gt 100 ]; then
            echo "Error: Percentage must be between 1 and 100." && exit 1
        fi
        MAX_CAP="$CLEAN_CAP"
        save_conf || { echo "Error: Failed to write $CONF."; exit 1; }
        echo "Set max plug-in percentage guard to ${MAX_CAP}%."
        _HT=$(get_active_hook); [ "$_HT" = "none" ] && _HT=$(detect_hook_type)

        if [ "$_HT" != "loopCmd" ] && [ "$_HT" != "loop" ] && [ "$MAX_CAP" -lt 100 ]; then
            echo "NOTE: Your ACC config uses '$_HT' (triggers at pause capacity), so maxcap is automatically bypassed."
        fi
        ;;
    notifycap)
        case "$2" in
            ''|*[!0-9]*) echo "Error: Provide a valid percentage 0-50 (e.g. acccal notifycap 15, or 0 to disable)" && exit 1 ;;
        esac
        CLEAN_NCAP=$(echo "$2" | sed 's/^0*//')
[ -z "$CLEAN_NCAP" ] && CLEAN_NCAP=0

        if [ "$CLEAN_NCAP" -gt 50 ]; then
            echo "Error: Notification threshold must be between 0 and 50." && exit 1
        fi
        NOTIFY_CAP="$CLEAN_NCAP"
        save_conf || { echo "Error: Failed to write $CONF."; exit 1; }
        if [ "$NOTIFY_CAP" -eq 0 ]; then
            echo "Low-battery calibration alert DISABLED."
        else
            echo "Set low-battery calibration alert threshold to ${NOTIFY_CAP}%."
            _HT=$(get_active_hook); [ "$_HT" = "none" ] && _HT=$(detect_hook_type)

            if [ "$_HT" != "loopCmd" ] && [ "$_HT" != "loop" ]; then
                echo "WARN: Your ACC config uses '$_HT'; unplugged alerts require ACC 'loop' or 'loopCmd'."
            fi

        fi
        ;;
        testnotify)
        CUR_CAP=$(cat /sys/class/power_supply/battery/capacity 2>/dev/null || echo "15")
        if post_notif "$CUR_CAP"; then
            echo "Sent test notification (Battery at ${CUR_CAP}%)."
        else
            echo "Error: Failed to send test notification."
            exit 1
        fi
        ;;
    edgecheck)
        run_edgecheck
        ;;
    plugcheck)
        run_plugcheck
        ;;
    ensure-hook)
        [ "${ENABLED:-1}" = "1" ] && register_hook
        ;;
    on)
        ENABLED=1
        save_conf || { echo "Error: Failed to write $CONF."; exit 1; }
        stop_old_daemons
        chmod 755 "$SCRIPT"
        if register_hook; then
            echo "Auto-calibration ENABLED (Hooked into ACC '$(detect_hook_type)' | 0 background processes)."
        elif [ ! -f "$ACC_CONF" ]; then
            echo "WARN: $ACC_CONF not found yet; hook will attach automatically once ACC initializes."
        else
            echo "WARN: Could not attach '$(detect_hook_type)' hook in $ACC_CONF."
        fi
        ;;
    off)
        ENABLED=0
        save_conf || { echo "Error: Failed to write $CONF."; exit 1; }
        stop_old_daemons
        if ! remove_hook; then
            echo "WARN: Auto-calibration paused in cal.conf, but failed to remove hook from $ACC_CONF."
        fi
        rm -f "$STATE_VERIFY" /dev/.acccal_force_pending "$DATA_DIR/force_defer_baseline"

        echo "Auto-calibration PAUSED (hook removed, files and settings kept)."
        ;;
    maxtemp)
        case "$2" in
            ''|*[!0-9]*) echo "Error: Provide a valid temperature 0-60 C (e.g. acccal maxtemp 38, or 0 to disable)" && exit 1 ;;
        esac
        CLEAN_TEMP=$(echo "$2" | sed 's/^0*//')
[ -z "$CLEAN_TEMP" ] && CLEAN_TEMP=0
        if [ "$CLEAN_TEMP" -gt 60 ]; then
            echo "Error: Temperature limit must be between 0 and 60 C." && exit 1
        fi
        MAX_TEMP="$CLEAN_TEMP"
        save_conf || { echo "Error: Failed to write $CONF."; exit 1; }
        if [ "$MAX_TEMP" -eq 0 ]; then
            echo "Thermal calibration guard DISABLED."
        else
            echo "Set max battery temperature guard to ${MAX_TEMP}C."
        fi
        ;;
    fallbackdays)
        case "$2" in
            ''|*[!0-9]*) echo "Error: Provide valid days 0-365 (e.g. acccal fallbackdays 45, or 0 to disable)" && exit 1 ;;
        esac
        CLEAN_FB=$(echo "$2" | sed 's/^0*//')
[ -z "$CLEAN_FB" ] && CLEAN_FB=0
        if [ "$CLEAN_FB" -gt 365 ]; then
            echo "Error: Fallback days must be between 0 and 365." && exit 1
        fi
        FALLBACK_DAYS="$CLEAN_FB"
        save_conf || { echo "Error: Failed to write $CONF."; exit 1; }
        if [ "$FALLBACK_DAYS" -eq 0 ]; then
            echo "Stalled-cycle safety net DISABLED."
        else
            echo "Set stalled-cycle safety net to ${FALLBACK_DAYS} days."
        fi
        ;;
    now)
        UNPLUGGED_FORCE=0
        if ! is_charging; then
            if [ "$2" = "--force" ]; then
                UNPLUGGED_FORCE=1
            else
                echo "Error: Charger is not connected. Plug in first, or run 'acccal now --force'."
                exit 1
            fi
        fi
        mkdir -p "$DATA_DIR"
        if [ "$UNPLUGGED_FORCE" -eq 1 ]; then
            touch /dev/.acccal_force_pending "$DATA_DIR/force_defer_baseline"
        fi
        if command -v acc >/dev/null 2>&1; then
            acc -f 100 -a || {
                [ "$UNPLUGGED_FORCE" -eq 1 ] && rm -f /dev/.acccal_force_pending "$DATA_DIR/force_defer_baseline"
                log_event "ERROR: 'acc -f 100 -a' failed on 'acccal now'"
                echo "Error: acc failed."
                exit 1
            }
        elif [ -x /dev/.vr25/acc/acc ]; then
            /dev/.vr25/acc/acc -f 100 -a || {
                [ "$UNPLUGGED_FORCE" -eq 1 ] && rm -f /dev/.acccal_force_pending "$DATA_DIR/force_defer_baseline"
                log_event "ERROR: '/dev/.vr25/acc/acc -f 100 -a' failed on 'acccal now'"
                echo "Error: acc failed."
                exit 1
            }
        else
            [ "$UNPLUGGED_FORCE" -eq 1 ] && rm -f /dev/.acccal_force_pending "$DATA_DIR/force_defer_baseline"
            log_event "ERROR: acc binary not found on 'acccal now'"
            echo "Error: acc binary not found." && exit 1
        fi
        rm -f "$STATE_NOTIF"
        if [ "$UNPLUGGED_FORCE" -eq 1 ]; then
            log_event "Armed unplugged 100% calibration via 'acccal now --force' (awaiting plug-in & 99% completion)."
            echo "Armed 100% calibration for next plug-in (baselines will update once 99% is reached)."
        else
            date +%s > "$STATE_VERIFY"
            CUR_C=$(get_cycle_count)
            [ -n "$CUR_C" ] && echo "$CUR_C" > "$STATE_CYCLE"
            date +%Y-%m > "$STATE_MONTH"
            date +%s > "$STATE_FALLBACK"
            date +%s > "$STATE_COOLDOWN"
            log_event "Manual 100% calibration triggered via 'acccal now' (Cycle ${CUR_C:-N/A})"
            echo "Forced one-time 100% calibration now and updated baseline."
        fi
        ;;
    version|-v|--version)
        echo "acccal $VERSION"
        echo "Credit: $CREDIT"
        ;;
    delete|uninstall)
        case "$2" in
            ""|--purge|--all) ;;
            *) echo "Error: Unknown option '$2'. Use 'acccal uninstall' or 'acccal uninstall --all'." && exit 1 ;;
        esac
        stop_old_daemons
        remove_hook
        rmdir "$DATA_DIR/plugins" 2>/dev/null
        rm -f /data/adb/vr25/bin/acccal "$SCRIPT" "$PID_FILE" /dev/.acccal_plug_state /dev/.acccal_low_sent /dev/.acccal_temp_deferred /dev/.acccal_force_pending "$DATA_DIR/force_defer_baseline"
        ACC_PATH=$(command -v acc 2>/dev/null)
ACC_DIR=""
[ -n "$ACC_PATH" ] && ACC_DIR=$(dirname "$ACC_PATH")
        for D in "$ACC_DIR" /debug_ramdisk /sbin /data/adb/ksu/bin /data/adb/ap/bin /data/adb/magisk /data/adb/vr25/bin; do
            [ -n "$D" ] && [ -L "$D/acccal" ] && rm -f "$D/acccal"
        done
        if [ "$2" = "--purge" ] || [ "$2" = "--all" ]; then
            rm -f "$CONF" "$LOG_FILE" "$STATE_CYCLE" "$STATE_FALLBACK" "$STATE_MONTH" "$STATE_COOLDOWN" "$STATE_NOTIF" "$STATE_VERIFY" "$DATA_DIR/config.txt.bak"
            echo "Uninstalled acccal completely (all configs, logs, and state files removed)."
        else
            echo "Uninstalled acccal (config and state files preserved in $DATA_DIR). Use 'acccal uninstall --all' to delete everything."
        fi
        ;;



    *)
        show_help
        ;;
esac
EOF
chmod 755 /data/adb/service.d/acc_monthly_cal.sh /data/adb/vr25/bin/acccal
if [ ! -s /data/adb/service.d/acc_monthly_cal.sh ] || [ ! -s /data/adb/vr25/bin/acccal ]; then
    echo "INSTALL FAILED: Script files were not written properly."
    exit 1
fi
ACC_PATH=$(command -v acc 2>/dev/null)
ACC_DIR=""
[ -n "$ACC_PATH" ] && ACC_DIR=$(dirname "$ACC_PATH")
for D in "$ACC_DIR" /debug_ramdisk /sbin /data/adb/ksu/bin /data/adb/ap/bin /data/adb/magisk; do
    [ -n "$D" ] && [ -w "$D" ] && ln -sf /data/adb/vr25/bin/acccal "$D/acccal"
done
if [ ! -f /data/adb/vr25/acc-data/last_cal_cycle ]; then
    CUR_C=$(/data/adb/vr25/bin/acccal status | awk -F'Cycle: | \\|' '/Current Battery Cycle:/ {print $2}')
    [ "$CUR_C" = "N/A" ] && CUR_C=""
    if [ -n "$CUR_C" ]; then
        echo "$CUR_C" > /data/adb/vr25/acc-data/last_cal_cycle
        echo "$(date '+%Y-%m-%d %H:%M:%S') | Initialized cycle baseline at $CUR_C" >> /data/adb/vr25/acc-data/cal.log
    fi
fi
[ ! -f /data/adb/vr25/acc-data/last_fallback_ts ] && date +%s > /data/adb/vr25/acc-data/last_fallback_ts
CUR_ENABLED=$(grep '^ENABLED=' /data/adb/vr25/acc-data/cal.conf 2>/dev/null | cut -d= -f2)
if [ "${CUR_ENABLED:-1}" = "0" ]; then
    /data/adb/vr25/bin/acccal off
    echo "INFO: Preserved paused state (ENABLED=0). Run 'acccal on' when ready to resume."
else
    /data/adb/vr25/bin/acccal on || {
        echo "INSTALL FAILED: Could not enable acccal."
        exit 1
    }
    if [ -f /data/adb/vr25/acc-data/config.txt ] && ! /data/adb/vr25/bin/acccal status | grep -q "Status: ACTIVE"; then
        echo "INSTALL FAILED: Could not attach native ACC hook to config.txt."
        exit 1
    fi
fi
/data/adb/vr25/bin/acccal status
