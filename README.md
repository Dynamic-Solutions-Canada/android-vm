# Android VM (headless emulator in WSL)

A shared Android emulator for app QA from WSL: Persistent and other apps. It runs API 37 with Google Play (x86_64) under WSL's nested KVM, with SwiftShader software graphics and no display server. The image was built on 2026-11-10 with command-line tools 16111833 and emulator 37.2.13 (`sdkmanager` installs the current stable emulator, so a rebuild may pick a newer one).

**Prefer the physical test phone.** Since 2026-11-25, app QA uses the dedicated test phone (a Pixel 5 on the home network; see `~/.claude/guides/home-devices.md` for its address and ADB connection). This VM is kept only as a fallback for work the phone cannot do; start it only then.

## Start, connect, stop

```bash
docker compose -f /development/android-vm/compose.yml up -d --build
docker exec android-vm adb wait-for-device shell getprop sys.boot_completed   # 1 when booted
docker compose -f /development/android-vm/compose.yml stop
```

`adb` is installed in the container, so `docker exec android-vm adb ...` needs nothing on the host. Tools outside the container can `adb connect 127.0.0.1:5555` (bound to loopback only) when they use the shared key: `ADB_VENDOR_KEYS=~/.local/share/android-vm/adb/adbkey`, or mount that directory read-only into a build container and point the variable at it. Google Play images ignore `-skip-adb-auth`, and an untrusted client shows as `unauthorized`.

WSL's memory is shared with every agent, so check `free -m` before starting it and stop it when done. The Windows test VMs (`/development/windows-build-tools/vm`) run on the Proxmox server since December 11, 2026, so they no longer compete with it for WSL's memory.

## What is retained

The AVD (`pixel`, Pixel 7 profile, 4 GiB guest RAM, 2 cores, 8 GiB data partition) lives in the `android-vm_avd` volume and is created only on first start. Recreating the container (`up -d --build`) refreshes only container state; it never wipes the AVD. Google sign-in, installed apps and their data survive restarts. Delete the volume only to deliberately start from a clean device.

The adb key in `~/.local/share/android-vm/adb` (directory mode 700) is created on first start and must stay stable: the device trusts the key present on its first boot and stores that trust on its data partition. If the key is lost or replaced, every client shows `unauthorized` and the fix is wiping the device data (deleting the volume).

## Limits and why

- 6.5 GiB memory hard cap with no swap and 768 PIDs, carried over from the previous VM.
- Four host CPUs for two guest cores: SwiftShader rendering competes with KVM, and a 2-CPU quota caused SystemUI startup ANRs during cold boot.
- `-crash-report-mode never`: an unattended crash-consent prompt previously blocked boots.

## Gotchas

- `sys.boot_completed=1` does not mean the UI is ready. A cold boot can still show a SystemUI "isn't responding" dialog while it settles; wait, close it once, and do not count it as an app regression.
- Inside the emulator, `10.0.2.2` is the android-vm container, not WSL. `adb reverse` tunnels to wherever its adb server runs, so `docker exec android-vm adb reverse` reaches the container, not WSL. For WSL services (such as Metro), run adb in WSL or a `--network host` container, `adb connect 127.0.0.1:5555`, then `adb reverse tcp:<port> tcp:<port>` from there.
- `adb install` from `docker exec` cannot see host paths. `docker cp` the APK into the container's `/tmp` first, then install from there.
- `uiautomator dump` can fail and leave an older XML file behind. Use a new filename each time and require fresh, nonempty output.
- Require a nonempty PNG before trusting `adb exec-out screencap -p` output.
