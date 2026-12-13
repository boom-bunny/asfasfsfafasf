#!/system/bin/sh
# Local one-shot alert for ArcBot 0.1.61, PokeScout 100% IV feed.
# Usage in Termux: sh /sdcard/Download/shundo.sh
# Only the Android log reader and notification commands need shell/root.
# No network requests, saved logs, simulated touches, or changes to either app.

set -u
set -f
mode=${1:-watch}
case "$mode" in
    watch|--test|--replay) ;;
    *) echo 'Usage: sh shundo.sh [--test | --replay]' >&2; exit 2 ;;
esac

# Only allow predefined commands through this function, never log text.
android_run() {
    case "$(id -u)" in
        0|2000) /system/bin/sh -c "$1" ;;
        *) su -c "$1" ;;
    esac
}

notify() {
    case "$1" in
        test)
            command_text='/system/bin/cmd notification post -v -t "Shundo alert test" shundo_watch "Test only. Check that you can hear or see this on UGPhone."' ;;
        found)
            command_text='/system/bin/cmd notification post -v -t "Possible shundo!" shundo_watch "PokeScout found a shiny on the 100% IV feed. Check the encounter now."' ;;
        *) return 1 ;;
    esac
    response=$(android_run "$command_text" 2>&1) || return 1
    case "$response" in
        *"posted:"*) return 0 ;;
        *) return 1 ;;
    esac
}

# Restrict to the PokeScout timing tag, and to ArcBot's UID where available.
# -T starts at the current time, ignoring old shiny events without clearing logs.
# --print keeps miss information visible while -m ends the stream on a shiny.
watch_events() {
    android_run '
        export PATH=/system/bin:/system/xbin
        help=$(logcat --help 2>&1)
        set -- -b main -v raw -s
        case "$help" in
            *--uid*)
                app_uid=$(cmd package list packages -U com.arcbot.dev |
                    sed -n "s/^package:com[.]arcbot[.]dev uid:\([0-9][0-9]*\)$/\1/p" | head -n 1)
                case "$app_uid" in
                    ""|*[!0-9]*) echo "Cannot identify com.arcbot.dev on this phone." >&2; exit 1 ;;
                esac
                set -- "$@" --uid="$app_uid" ;;
        esac
        case "$help" in
            *--print*) set -- "$@" --print ;;
            *) echo "This logcat can only show the final match." >&2 ;;
        esac
        start=$(date +%s.%N)
        case "$start" in
            *[!0-9.]*|*.) start=$(( $(date +%s) + 1 )).000; sleep 1 ;;
        esac
        echo "Listening now. Leave Termux open in the background. Ctrl+C stops the alert." >&2
        exec logcat -T "$start" -m 1 -e "^outcome=shiny refresh=" "$@" ArcBotScoutTiming:I
    '
}

read_events() {
    checked=0
    missing=0
    other=0
    seen=0
    while IFS= read -r line; do
        case "$line" in outcome=*' refresh='*) ;; *) continue ;; esac
        outcome=${line%% *}
        result=${outcome#outcome=}
        case "$result" in
            shiny)
                printf '\n*** POSSIBLE SHUNDO ***\nPokeScout reported a shiny. Check the encounter and verify its IVs.\n'
                if [ "$mode" != --replay ]; then
                    printf '\007'
                    if ! notify found </dev/null; then
                        echo 'Android did not confirm the notification. Check the game now.' >&2
                    fi
                    printf '\007'
                fi
                echo 'Alert finished. Run the script again for another hunt.'
                return 0 ;;
            ordinary) checked=$((checked+1)); msg='Non-shiny' ;;
            missing)
                missing=$((missing+1))
                case " $line " in
                    *' stage=waiting-map '*) msg='No map data' ;;
                    *' stage=position-mismatch '*) msg='No spawn at that position' ;;
                    *' stage=out-of-range '*) msg='Out of range' ;;
                    *) msg='No matching spawn' ;;
                esac ;;
            duplicate) other=$((other+1)); msg='Already checked' ;;
            ambiguous|limit|interrupted|unknown)
                other=$((other+1)); msg="PokeScout reported $result. Check the session" ;;
            *) continue ;;
        esac
        seen=$((seen+1))
        printf '%s  |  non-shiny %d  missing %d  other %d\n' "$msg" "$checked" "$missing" "$other"
    done
    if [ "$mode" = --replay ]; then
        echo 'End of replay. No shiny result.'
        return 0
    fi
    echo "Log reader ended after $seen results. No alert is running." >&2
    return 1
}

if [ "$mode" = --replay ]; then
    echo 'Local replay only. Phone notifications are disabled.'
    read_events
    exit $?
fi
if [ ! -x /system/bin/logcat ]; then
    echo 'Run this in Termux on the Android phone running ArcBot.' >&2
    exit 1
fi
echo 'PokeScout | 100% IV feed | one-shot shiny alert'
if notify test; then
    echo 'Android confirmed the test notification. Check the notification shade and sound.'
else
    echo 'No notification confirmation. Check the notification shade. Terminal alerts will still work.' >&2
fi
if [ "$mode" = --test ]; then exit 0; fi
echo 'Use the 100% IV feed. This reports a shiny, not an independent IV check.'
watch_events | read_events
