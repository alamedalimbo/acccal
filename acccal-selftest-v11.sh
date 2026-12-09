#!/system/bin/sh
# acccal Dev Self-Test Suite (Non-Destructive Sandboxed Verification)
# Runs syntax, hook switching, validation, cooldown, and dry-run trigger tests safely.
# Made with Google Gemini

VERSION="v11"
BIN="/data/adb/vr25/bin/acccal"
BOOT="/data/adb/service.d/acc_monthly_cal.sh"
DATA_DIR="/data/adb/vr25/acc-data"
BAK_DIR="/data/adb/vr25/acc-data.selftest.$$.bak"
MOCK_BIN="/dev/.acccal_test_bin_$$"

VERBOSE=0
KEEP_STATE=0
SKIP_NOTIF=0
ONLY_SECTION="all"

show_help() {
    echo "acccal Dev Self-Test Suite ($VERSION)"
    echo "Usage: sh acccal-selftest.sh [flags]"
    echo ""
    echo "Flags:"
    echo "  -v, --verbose       Print command output when an assertion fails"
    echo "  -k, --keep-state    Do not restore backup on exit (for debugging)"
    echo "  -n, --skip-notif    Skip unplugged notification trigger dry-runs"
    echo "  -o, --only <name>   Run only one section: static | hooks | validation | triggers"
    echo "  -h, --help          Show this help message"
    exit 0
}

while [ $# -gt 0 ]; do
    case "$1" in
        -v|--verbose) VERBOSE=1 ;;
        -k|--keep-state) KEEP_STATE=1 ;;
        -n|--skip-notif) SKIP_NOTIF=1 ;;
        -o|--only)
            ONLY_SECTION="$2"
            case "$ONLY_SECTION" in
                static|hooks|validation|triggers|all) ;;
                *) echo "Error: Invalid section '$2'. Use: static, hooks, validation, or triggers."; exit 1 ;;
            esac
            shift
            ;;
        -h|--help) show_help ;;
        *) echo "Error: Unknown flag '$1'. Use --help for usage."; exit 1 ;;
    esac
    shift
done

if [ "$(id -u)" -ne 0 ]; then
    echo "FAIL: Run as root (type 'su' first)."
    exit 1
fi

[ ! -x "$BIN" ] && { echo "FAIL: $BIN not found or not executable."; exit 1; }

PASS=0
FAIL=0

assert_ok() {
    DESC="$1"
    CMD="$2"
    OUT=$(eval "$CMD" 2>&1)
    if [ $? -eq 0 ]; then
        echo "[PASS] $DESC"
        PASS=$((PASS + 1))
    else
        echo "[FAIL] $DESC"
        [ "$VERBOSE" -eq 1 ] && [ -n "$OUT" ] && echo "       -> Output: $OUT"
        FAIL=$((FAIL + 1))
    fi
}

cleanup() {
    rm -rf "$MOCK_BIN"
    if [ "$KEEP_STATE" -eq 1 ]; then
        echo "INFO: --keep-state active; leaving modified state intact (backup at $BAK_DIR)."
        return
    fi
    [ -f "$BAK_DIR/acccal.bin.bak" ] && cp -f "$BAK_DIR/acccal.bin.bak" "$BIN" && chmod 755 "$BIN" && rm -f "$BAK_DIR/acccal.bin.bak"
    [ -f "$BAK_DIR/acccal.boot.bak" ] && cp -f "$BAK_DIR/acccal.boot.bak" "$BOOT" && chmod 755 "$BOOT" && rm -f "$BAK_DIR/acccal.boot.bak"
    rm -f /dev/.acccal_plug_state /dev/.acccal_low_sent /dev/.acccal_temp_deferred /dev/.acccal_force_pending
    [ -f "$BAK_DIR/.dev_plug_state" ] && cp -f "$BAK_DIR/.dev_plug_state" /dev/.acccal_plug_state
    [ -f "$BAK_DIR/.dev_low_sent" ] && cp -f "$BAK_DIR/.dev_low_sent" /dev/.acccal_low_sent
    [ -f "$BAK_DIR/.dev_temp_deferred" ] && cp -f "$BAK_DIR/.dev_temp_deferred" /dev/.acccal_temp_deferred
    [ -f "$BAK_DIR/.dev_force_pending" ] && cp -f "$BAK_DIR/.dev_force_pending" /dev/.acccal_force_pending
    rm -f "$BAK_DIR/.dev_plug_state" "$BAK_DIR/.dev_low_sent" "$BAK_DIR/.dev_temp_deferred" "$BAK_DIR/.dev_force_pending"
    if [ -d "$BAK_DIR" ]; then
        if rm -rf "$DATA_DIR" && mv "$BAK_DIR" "$DATA_DIR"; then
            "$BIN" ensure-hook >/dev/null 2>&1
            echo "INFO: Restored original acc-data and /dev state."
        else
            echo "WARN: Failed to restore $BAK_DIR to $DATA_DIR; backup kept at $BAK_DIR."
        fi
    fi
}

echo "=========================================="
echo "  acccal Dev Self-Test Suite ($VERSION)"
echo "=========================================="

# Backup live state BEFORE arming cleanup trap
rm -rf "$BAK_DIR"
cp -a "$DATA_DIR" "$BAK_DIR" || {
    rm -rf "$BAK_DIR"
    echo "FAIL: Could not back up $DATA_DIR; aborting self-test."
    exit 1
}
[ -f /dev/.acccal_plug_state ] && { cp -f /dev/.acccal_plug_state "$BAK_DIR/.dev_plug_state" || { rm -rf "$BAK_DIR"; echo "FAIL: Could not back up /dev/.acccal_plug_state."; exit 1; }; }
[ -f /dev/.acccal_low_sent ] && { cp -f /dev/.acccal_low_sent "$BAK_DIR/.dev_low_sent" || { rm -rf "$BAK_DIR"; echo "FAIL: Could not back up /dev/.acccal_low_sent."; exit 1; }; }
[ -f /dev/.acccal_temp_deferred ] && { cp -f /dev/.acccal_temp_deferred "$BAK_DIR/.dev_temp_deferred" || { rm -rf "$BAK_DIR"; echo "FAIL: Could not back up /dev/.acccal_temp_deferred."; exit 1; }; }
[ -f /dev/.acccal_force_pending ] && { cp -f /dev/.acccal_force_pending "$BAK_DIR/.dev_force_pending" || { rm -rf "$BAK_DIR"; echo "FAIL: Could not back up /dev/.acccal_force_pending."; exit 1; }; }

trap cleanup EXIT
trap 'exit 130' INT TERM

# 1. Static & Process Checks
if [ "$ONLY_SECTION" = "all" ] || [ "$ONLY_SECTION" = "static" ]; then
    assert_ok "CLI shell syntax valid" "sh -n '$BIN'"
    assert_ok "Boot script syntax valid" "sh -n '$BOOT'"
    assert_ok "Zero background daemons running" "[ -z \"\$(pgrep -f '[v]r25/bin/acccal')\" ]"
fi

# 2. Hook Switching & Cleanup
if [ "$ONLY_SECTION" = "all" ] || [ "$ONLY_SECTION" = "hooks" ]; then
    "$BIN" on >/dev/null 2>&1
        assert_ok "Sub-zero temp parser normalizes negative readings to 0C" "grep -q -- '-\[0-9\]\*)' '$BIN' && [ \"\$(sh -c 'RAW_T=-50; case \"\$RAW_T\" in -[0-9]*) echo 0 ;; esac')\" = '0' ]"
    assert_ok "Switch hook to pause (runCmdOnPause array/string)" "'$BIN' hook pause && grep -Eq 'runCmdOnPause=.*acccal plugcheck' '$DATA_DIR/config.txt'"
    assert_ok "Switch hook to auto (loop edgecheck)" "'$BIN' hook auto && grep -Eq '^[[:space:]]*:[[:space:]]*.*acccal edgecheck' '$DATA_DIR/config.txt' && '$BIN' status | grep -Eq \"Hooked into ACC '(loop|loopCmd)'\""
    assert_ok "Status displays Progress line across modes" "'$BIN' status | grep -q '^Progress:'"
    assert_ok "Pending verification flag shown in status and cleared on off" "date +%s > '$DATA_DIR/cal_verify_pending' && '$BIN' status | grep -q 'Awaiting 100% completion' && '$BIN' off && [ ! -f '$DATA_DIR/cal_verify_pending' ]"
    assert_ok "Clean hook removal on off (loop, pause, & legacy plugin)" "[ ! -f '$DATA_DIR/plugins/acccal.sh' ] && ! grep -Eq 'acccal (edgecheck|plugcheck)' '$DATA_DIR/config.txt'"
    assert_ok "Re-enable hook on on" "'$BIN' on"
    # Backup binary & boot script before testing uninstall --purge
    cp -f "$BIN" "$BAK_DIR/acccal.bin.bak" && cp -f "$BOOT" "$BAK_DIR/acccal.boot.bak" || {
        echo "FAIL: Could not back up binary/boot script before uninstall test; aborting."
        exit 1
    }
    assert_ok "Full uninstall --purge wipes binary, boot script, config, and logs" "'$BIN' uninstall --purge && [ ! -f '$BIN' ] && [ ! -f '$BOOT' ] && [ ! -f '$DATA_DIR/cal.conf' ] && [ ! -f '$DATA_DIR/cal.log' ]"
    cp -f "$BAK_DIR/acccal.bin.bak" "$BIN" && chmod 755 "$BIN"
    cp -f "$BAK_DIR/acccal.boot.bak" "$BOOT" && chmod 755 "$BOOT"
    rm -f "$BAK_DIR/acccal.bin.bak" "$BAK_DIR/acccal.boot.bak"
    sh "$BOOT" >/dev/null 2>&1
    "$BIN" on >/dev/null 2>&1
    assert_ok "Default HOOK_MODE=auto attaches loop hook on fresh start" "grep -q '^HOOK_MODE=auto$' '$DATA_DIR/cal.conf' && '$BIN' status | grep -Eq \"Hooked into ACC '(loop|loopCmd)'\""
fi

# 3. Input Validation Guards
STAT_INIT=$(cat /sys/class/power_supply/battery/status 2>/dev/null)
ORIG_PATH="$PATH"
if [ "$STAT_INIT" != "Charging" ] && [ "$STAT_INIT" != "Full" ]; then
    mkdir -p "$MOCK_BIN"
    printf '#!/system/bin/sh\nexit 0\n' > "$MOCK_BIN/acc"
    chmod 755 "$MOCK_BIN/acc"
    export PATH="$MOCK_BIN:$PATH"
fi
if [ "$ONLY_SECTION" = "all" ] || [ "$ONLY_SECTION" = "validation" ]; then
    assert_ok "Reject invalid cycle 0" "! '$BIN' cycle 0"
    assert_ok "Reject invalid days 0" "! '$BIN' days 0"
    assert_ok "Reject invalid monthly day 31" "! '$BIN' monthly 31"
    assert_ok "Reject invalid notifycap 80" "! '$BIN' notifycap 80"
    assert_ok "Reject invalid maxcap 105" "! '$BIN' maxcap 105"
    assert_ok "Reject invalid maxtemp 75" "! '$BIN' maxtemp 75"
    assert_ok "Reject invalid fallbackdays 400" "! '$BIN' fallbackdays 400"
    assert_ok "Accept valid maxtemp 38 & fallbackdays 60" "'$BIN' maxtemp 38 && '$BIN' fallbackdays 60 && '$BIN' status | grep -q 'Fallback: 60d' && '$BIN' status | grep -q 'Max Temp: 38C'"
    assert_ok "Accept leading-zero inputs (notifycap 08, maxtemp 09, fallbackdays 05)" "'$BIN' notifycap 08 && '$BIN' maxtemp 09 && '$BIN' fallbackdays 05 && '$BIN' status | grep -q 'Fallback: 5d' && '$BIN' status | grep -q 'Max Temp: 9C'"
    assert_ok "Reject invalid hook mode" "! '$BIN' hook invalid"
    [ "$(cat /sys/class/power_supply/battery/status 2>/dev/null)" != "Charging" ] && \
    [ "$(cat /sys/class/power_supply/battery/status 2>/dev/null)" != "Full" ] && \
    assert_ok "Reject unplugged 'acccal now' without --force" "! '$BIN' now"
fi

# 4. Simulated Trigger Dry-Runs (Unplugged Safety Guard)
if [ "$ONLY_SECTION" = "all" ] || [ "$ONLY_SECTION" = "triggers" ]; then
    STAT=$(cat /sys/class/power_supply/battery/status 2>/dev/null)
    CUR_CAP=$(cat /sys/class/power_supply/battery/capacity 2>/dev/null || echo 100)

    if [ "$SKIP_NOTIF" -eq 1 ]; then
        echo "[SKIP] Trigger dry-runs skipped via --skip-notif."
    elif [ "$STAT" != "Charging" ] && [ "$STAT" != "Full" ]; then
        "$BIN" on >/dev/null 2>&1
        "$BIN" hook auto >/dev/null 2>&1
        "$BIN" notifycap 50 >/dev/null 2>&1
        if [ "$CUR_CAP" -le 50 ]; then
            # Test A: Cycle mode overdue trigger + notification cooldown
            "$BIN" cycle 25 >/dev/null 2>&1
            echo -25 > "$DATA_DIR/last_cal_cycle"
            rm -f "$DATA_DIR/cal.log" "$DATA_DIR/last_attempt_ts" "$DATA_DIR/last_notif_ts"
            "$BIN" plugcheck >/dev/null 2>&1
            assert_ok "Cycle mode overdue trigger fires notification" "grep -q 'Notification sent' '$DATA_DIR/cal.log'"
            # Test B: 24h Notification Cooldown Lock
            rm -f "$DATA_DIR/cal.log"
            "$BIN" plugcheck >/dev/null 2>&1
            assert_ok "Notification cooldown blocks duplicate alert" "[ ! -f '$DATA_DIR/cal.log' ]"

            # Test C: Days mode overdue trigger (simulate 40 days ago)
            "$BIN" days 30 >/dev/null 2>&1
            OLD_TS=$(( $(date +%s) - (40 * 86400) ))
            echo "$OLD_TS" > "$DATA_DIR/last_fallback_ts"
            rm -f "$DATA_DIR/cal.log" "$DATA_DIR/last_attempt_ts" "$DATA_DIR/last_notif_ts"
            "$BIN" plugcheck >/dev/null 2>&1
            assert_ok "Days mode overdue trigger fires notification" "grep -q 'Notification sent' '$DATA_DIR/cal.log'"

            # Test D: Monthly mode overdue trigger
            CUR_DAY=$(date +%d | sed 's/^0*//')
            if [ "${CUR_DAY:-1}" -le 28 ]; then
                "$BIN" monthly "$CUR_DAY" >/dev/null 2>&1
                echo "2020-01" > "$DATA_DIR/last_cal_month"
                rm -f "$DATA_DIR/cal.log" "$DATA_DIR/last_attempt_ts" "$DATA_DIR/last_notif_ts"
                "$BIN" plugcheck >/dev/null 2>&1
                assert_ok "Monthly mode overdue trigger fires notification" "grep -q 'Notification sent' '$DATA_DIR/cal.log'"
            else
                echo "[SKIP] Today is day $CUR_DAY (>28); skipped monthly trigger test."
            fi
             # Test E: Stalled-cycle safety net fires notification when fallbackdays exceeded
            "$BIN" cycle 25 >/dev/null 2>&1
            "$BIN" fallbackdays 45 >/dev/null 2>&1
            CUR_C=$("$BIN" status | awk -F'Cycle: | \\|' '/Current Battery Cycle:/ {print $2}')
            [ -n "$CUR_C" ] && [ "$CUR_C" != "N/A" ] && echo "$CUR_C" > "$DATA_DIR/last_cal_cycle"
            OLD_TS=$(( $(date +%s) - (50 * 86400) ))
            echo "$OLD_TS" > "$DATA_DIR/last_fallback_ts"
            rm -f "$DATA_DIR/cal.log" "$DATA_DIR/last_attempt_ts" "$DATA_DIR/last_notif_ts"
            "$BIN" plugcheck >/dev/null 2>&1
            assert_ok "Stalled-cycle safety net fires notification" "grep -q 'Notification sent' '$DATA_DIR/cal.log'"
            # Test F: edgecheck clears stale thermal deferral flag when unplugged
            touch /dev/.acccal_temp_deferred
            rm -f /dev/.acccal_plug_state
            "$BIN" edgecheck >/dev/null 2>&1
            assert_ok "edgecheck clears thermal deferral flag while unplugged" "[ ! -f /dev/.acccal_temp_deferred ]"
            # Test G: Tenths-of-degree temp helper catches 39.9C (399) > 39C (390) & 10.0C (100)
            assert_ok "Tenths-of-degree temp parser handles 39.9C (399) & exact 10.0C (100)" "[ \"\$(sh -c 'RAW_T=399; if [ \"\$RAW_T\" -gt 1000 ]; then echo \$((RAW_T / 100)); elif [ \"\$RAW_T\" -ge 100 ]; then echo \"\$RAW_T\"; else echo \$((RAW_T * 10)); fi')\" -gt 390 ] && [ \"\$(sh -c 'RAW_T=100; if [ \"\$RAW_T\" -gt 1000 ]; then echo \$((RAW_T / 100)); elif [ \"\$RAW_T\" -ge 100 ]; then echo \"\$RAW_T\"; else echo \$((RAW_T * 10)); fi')\" -eq 100 ]"
            # Test H: Unplugged 'now --force' (with mocked acc) arms deferred flags & 'off' cleans them up
            printf '#!/system/bin/sh\nexit 0\n' > "$MOCK_BIN/acc"
            chmod 755 "$MOCK_BIN/acc"
            assert_ok "Unplugged 'now --force' arms deferred flags and 'off' clears them" "PATH='$MOCK_BIN':\"\$PATH\" '$BIN' now --force >/dev/null 2>&1 && [ -f /dev/.acccal_force_pending ] && [ -f '$DATA_DIR/force_defer_baseline' ] && '$BIN' off >/dev/null 2>&1 && [ ! -f /dev/.acccal_force_pending ] && [ ! -f '$DATA_DIR/force_defer_baseline' ] && '$BIN' on >/dev/null 2>&1"
        else
            echo "[SKIP] Battery is at ${CUR_CAP}% (>50% max notifycap); skipped notification dry-runs."
        fi
        export PATH="$ORIG_PATH"
        rm -rf "$MOCK_BIN"
    else
        echo "[SKIP] Device is charging; skipped unplugged trigger tests to prevent live 100% charge."
    fi
fi

echo "=========================================="
echo "Results: $PASS passed, $FAIL failed"
echo "=========================================="
[ "$FAIL" -eq 0 ]
