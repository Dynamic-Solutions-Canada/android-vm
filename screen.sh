#!/usr/bin/env bash
# Show the Android VM's screen in a window on Windows, with mouse and keyboard, through scrcpy. Use it
# for what needs a person at the screen, such as signing in to Google. From WSL, with the VM up:
#   /development/android-vm/screen.sh
#
# scrcpy is the portable Windows build, unpacked from its GitHub release into
# %LOCALAPPDATA%\Programs\scrcpy\scrcpy-win64-v<version> (checksum checked against the release). It
# reaches the emulator at 127.0.0.1:5555, which Windows forwards to WSL's loopback and so to the VM's
# SSH tunnel. Its adb runs as a separate server on its own port, so the adb server Windows already
# relays to WSL is not disturbed, and reads the shared key from WSL; the key is never copied to Windows.
set -euo pipefail

SERIAL=127.0.0.1:5555
# A port of its own for scrcpy's adb server (WSL's own adb server owns 5037, relayed to Windows).
ADB_PORT=5039

# Phase 1: find the newest unpacked scrcpy.
local_appdata="$(wslpath "$(cmd.exe /c 'echo %LOCALAPPDATA%' 2>/dev/null | tr -d '\r')")"
scrcpy_dir="$(ls -d "$local_appdata"/Programs/scrcpy/scrcpy-win64-v* 2>/dev/null | sort -V | tail -1)"
if [[ -z "$scrcpy_dir" ]]; then
    echo "screen.sh: scrcpy is not unpacked under %LOCALAPPDATA%\\Programs\\scrcpy; see the README" >&2
    exit 1
fi

# Phase 2: hand the key path and the adb port to the Windows programs (WSLENV passes them across, /w
# translating the key's path), connect, then open the window. The adb server stays running for
# scrcpy; `screen.sh stop` ends it.
export ADB_VENDOR_KEYS="$HOME/.local/share/android-vm/adb/adbkey"
export ANDROID_ADB_SERVER_PORT=$ADB_PORT
export WSLENV="${WSLENV:+$WSLENV:}ADB_VENDOR_KEYS/p:ANDROID_ADB_SERVER_PORT"
adb_exe="$scrcpy_dir/adb.exe"

if [[ "${1:-}" == stop ]]; then
    "$adb_exe" kill-server
    exit 0
fi

"$adb_exe" connect "$SERIAL" >/dev/null
if ! "$adb_exe" -s "$SERIAL" get-state >/dev/null 2>&1; then
    "$adb_exe" devices >&2
    echo "screen.sh: $SERIAL is not ready; start the VM first (see the README)" >&2
    exit 1
fi
if [[ "${1:-}" == check ]]; then
    echo "screen.sh: $SERIAL ready for scrcpy ($(basename "$scrcpy_dir"))"
    exit 0
fi
cd "$scrcpy_dir"
exec ./scrcpy.exe -s "$SERIAL" --window-title "Android VM" --stay-awake
