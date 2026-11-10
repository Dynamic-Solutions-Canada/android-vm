#!/usr/bin/env bash
# Create the retained AVD on first start, then boot it headless with adb reachable from WSL.
set -euo pipefail

AVD=pixel

# Phase 1: first start only. The AVD lives in a named volume and is never recreated.
if [[ ! -d "$ANDROID_AVD_HOME/$AVD.avd" ]]; then
    echo no | avdmanager create avd -n "$AVD" -k "$SYSTEM_IMAGE" -d pixel_7
    # Room for app installs, hardware keyboard for adb input, guest size within the cap.
    printf 'disk.dataPartition.size=8G\nhw.keyboard=yes\nhw.ramSize=4096\nhw.cpu.ncore=2\n' \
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
# publish. Relay 0.0.0.0:5556 to it; compose publishes 5556 on host loopback 5555.
socat TCP-LISTEN:5556,fork,reuseaddr TCP:127.0.0.1:5555 &

# -crash-report-mode never: an unattended crash-consent prompt blocked earlier boots.
exec emulator -avd "$AVD" -no-window -no-audio -no-boot-anim -gpu swiftshader_indirect \
    -no-snapshot-save -crash-report-mode never -accel on -ports 5554,5555 -skip-adb-auth
