#!/bin/bash
# LeanKeys unattended update: swaps the app bundle once the running app has quit, then relaunches.
# Usage: swap-update.sh <new .app on the mounted image> <installed .app> <mount point> <dmg> <pid to wait for>
# Whatever happens, including SIGINT/SIGTERM/SIGHUP at logout or shutdown, the EXIT trap puts the old app back if
# it was moved aside and nothing replaced it, detaches the image, and deletes the DMG. On normal exit or SIGINT it
# opens <installed .app> so either the new or the old app comes back; on SIGTERM/SIGHUP (logout/shutdown) it skips
# relaunching. The old app is removed only after the new one is in place.
SRC="$1"
DEST="$2"
MOUNT="$3"
DMG="$4"
PID="$5"

RELAUNCH=1

finish() {
    trap - EXIT INT TERM HUP
    [ ! -e "$DEST" ] && [ -e "$DEST.old" ] && mv "$DEST.old" "$DEST"
    hdiutil detach "$MOUNT" -quiet
    rm -f "$DMG"
    case "$0" in
        "${TMPDIR:-/tmp}"/leankeys-swap-*.sh|*/leankeys-swap-*.sh)
            rm -f "$0" ;;
    esac
    if [ "$RELAUNCH" -eq 1 ]; then
        open "$DEST"
    fi
}
# A signal exits through the EXIT trap, so finish runs exactly once.
# Do not relaunch on TERM/HUP (logout or shutdown).
trap finish EXIT
trap 'exit 1' INT
trap 'RELAUNCH=0; exit 1' TERM HUP

WAIT_COUNT=0
while kill -0 "$PID" 2>/dev/null; do
    WAIT_COUNT=$((WAIT_COUNT + 1))
    [ "$WAIT_COUNT" -ge 150 ] && exit 1
    sleep 0.2
done

# A previous run that died between the two moves left only .old: put it back before clearing leftovers.
if [ ! -e "$DEST" ] && [ -e "$DEST.old" ]; then mv "$DEST.old" "$DEST"; fi
rm -rf "$DEST.new" "$DEST.old"
if ! ditto "$SRC" "$DEST.new"; then
    rm -rf "$DEST.new"
    exit 1
fi
if ! mv "$DEST" "$DEST.old"; then
    rm -rf "$DEST.new"
    exit 1
fi
if ! mv "$DEST.new" "$DEST"; then
    rm -rf "$DEST"
    mv "$DEST.old" "$DEST"
    rm -rf "$DEST.new"
    exit 1
fi
rm -rf "$DEST.old"
exit 0
