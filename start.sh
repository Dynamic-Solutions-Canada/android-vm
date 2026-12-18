#!/usr/bin/env bash
# Create the retained AVD on first start, then boot it headless with adb reachable from outside the container.
set -euo pipefail

AVD=pixel

# Phase 1: first start only. The AVD lives in a named volume and is never recreated.
if [[ ! -d "$ANDROID_AVD_HOME/$AVD.avd" ]]; then
    echo no | avdmanager create avd -n "$AVD" -k "$SYSTEM_IMAGE" -d pixel_7
    # Room for app installs and language packs (an existing AVD's storage cannot be grown later),
    # hardware keyboard for adb input, guest size within the cap.
    printf 'disk.dataPartition.size=32G\nhw.keyboard=yes\nhw.ramSize=6144\nhw.cpu.ncore=4\n' \
        >> "$ANDROID_AVD_HOME/$AVD.avd/config.ini"
fi

# Phase 2a: the device trusts the adb key present at its first boot (Google Play images
# ignore -skip-adb-auth), so keep one stable key in the host mount, owned by the host
# user, and copy it into this container's ~/.android before the emulator starts.
if [[ ! -f /keys/adbkey ]]; then
    adb keygen /keys/adbkey >/dev/null
    chown "$(stat -c %u:%g /keys)" /keys/adbkey /keys/adbkey.pub
    chmod 600 /keys/adbkey
fi
mkdir -p /root/.android
cp /keys/adbkey /keys/adbkey.pub /root/.android/

# Phase 2: a container stop can leave emulator locks behind. Only this container uses
# the AVD volume, so stale locks here never belong to another live emulator.
rm -f "$ANDROID_AVD_HOME/$AVD.avd/"*.lock

# Phase 3: the emulator binds adb to the container's loopback, which Docker cannot
# publish. Relay 0.0.0.0:5556 to it; compose publishes 5556 as the VM's port 5555.
socat TCP-LISTEN:5556,fork,reuseaddr TCP:127.0.0.1:5555 &

# Phase 4: stopping the container powers Android off properly. The emulator's own response to a stop
# signal is closer to pulling the battery, which has left half-written app records before. If Android
# does not answer, the emulator is stopped directly, well inside the container's one-minute grace.
emulator_pid=
power_off() {
    trap - TERM INT
    timeout 10 adb -s emulator-5554 shell reboot -p >/dev/null 2>&1 || true
    for _ in $(seq 35); do
        kill -0 "$emulator_pid" 2>/dev/null || exit 0
        sleep 1
    done
    echo "start-emulator: Android did not power off in time; stopping the emulator"
    kill "$emulator_pid" 2>/dev/null || true
    wait "$emulator_pid" || true
    exit 0
}
trap power_off TERM INT

# -crash-report-mode never: an unattended crash-consent prompt blocked earlier boots.
# -no-snapshot: always a cold boot, so a saved state never hides or outlives a restart.
emulator -avd "$AVD" -no-window -no-audio -no-boot-anim -gpu swiftshader_indirect \
    -no-snapshot -crash-report-mode never -accel on -ports 5554,5555 -skip-adb-auth &
emulator_pid=$!

# Phase 5: a boot watchdog. About once in 15 cold boots on Proxmox, Android stopped partway through
# booting and never recovered; a restart booted normally. A healthy boot takes 25 to 55 seconds. If it
# has not completed in three minutes by the clock (each check can itself wait five seconds on a stuck
# device), stop the emulator, so the container exits and Docker starts it again.
watchdog_seconds=180
(
    deadline=$((SECONDS + watchdog_seconds))
    while (( SECONDS < deadline )); do
        sleep 2
        booted=$(timeout 5 adb -s emulator-5554 shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)
        [[ "$booted" == 1 ]] && exit 0
    done
    echo "start-emulator: Android did not finish booting in $watchdog_seconds seconds; restarting"
    kill "$emulator_pid" 2>/dev/null
) &

wait "$emulator_pid"
