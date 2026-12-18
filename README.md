# Android VM (headless emulator on the Proxmox server)

A shared Android emulator for app QA from WSL: Persistent and other apps. It runs API 37 with Google Play (x86_64) in a Docker container inside `android`, a Debian VM on the Proxmox server beside the Windows test VMs, using nested KVM and SwiftShader software graphics with no display server. Since December 17, 2026 it no longer runs in WSL, so it takes nothing from WSL's memory. The image there was built that day with command-line tools 16111833, emulator 37.3.10 and system image revision 7 (`sdkmanager` installs the current stable emulator and image, so a rebuild may pick newer ones).

**Prefer the physical test phone** (a Pixel 5 on the home network; see `~/.claude/guides/home-devices.md` for which Android test target to use when). This VM is the fallback for work the phone cannot do.

## Start, connect, stop

The Windows test VMs' script in `/development/windows-build-tools` starts the VM and opens its SSH tunnel; the emulator container starts with the VM.

```bash
/development/windows-build-tools/vm/remote.sh up android
ADB_VENDOR_KEYS=~/.local/share/android-vm/adb/adbkey adb connect 127.0.0.1:5555
/development/windows-build-tools/vm/remote.sh down android
```

The VM takes about 15 seconds to answer SSH and Android about 30 more to finish booting (`adb -s 127.0.0.1:5555 shell getprop sys.boot_completed` prints 1). `down` powers Android off properly before the VM stops. `remote.sh status android` shows the VM, the tunnel and the server's free memory and disk. `ssh android` reaches the Debian guest while the tunnel is open.

adb sees the emulator at `127.0.0.1:5555` on WSL's loopback, the same address as before the move, and only through the tunnel. The shared adb key is required: `ADB_VENDOR_KEYS=~/.local/share/android-vm/adb/adbkey`, set when the adb server starts (restart it with the variable set if it says `unauthorized` and mentions `$ADB_VENDOR_KEYS`). A container on a Docker network cannot reach WSL's loopback; Persistent's `npm run android:emulator` shows how to add a forward to the tunnel for one (it listens on that network's gateway). Google Play images ignore `-skip-adb-auth`.

The server is reached over the internet, about 15 ms away, so `adb install` and screenshots take a second or two.

## Seeing and using the screen

`screen.sh` opens the emulator's screen in a window on Windows, with mouse and keyboard, through scrcpy. Use it for what needs a person, such as signing in to Google once on a new device. With the VM up, run it from WSL; `screen.sh check` proves the connection without opening a window, and `screen.sh stop` ends its adb server when done.

scrcpy is the portable Windows build, unpacked into `%LOCALAPPDATA%\Programs\scrcpy\scrcpy-win64-v<version>` from its GitHub release (5.1 on December 17, 2026, its SHA-256 checked against the release). To update it, unpack a newer release beside the old one, after checking its checksum; the script picks the newest. Its adb uses its own server port (5039), and reads the shared key from WSL, so nothing private is copied to Windows.

## The VM

| Setting | Value |
| --- | --- |
| Proxmox VM | 112, `android` (ssh alias `proxmox` reaches the server) |
| Guest | Debian 13 cloud image, user `ryan`, key-only SSH (alias `android`, local port 2231) |
| Size | 12 GB memory, 8 cores at a low CPU weight (`cpuunits 50`), 96 GB qcow2 disk with `discard=on` |
| Network | `vmbr1`, the server's private NAT bridge, fixed address 10.77.0.112 (cloud-init) |
| Backup | Excluded from the nightly `pbs-guests` job, like the Windows VMs; a lost VM is rebuilt and signed in again |

`guest-setup.sh` prepares the guest and is safe to re-run: Docker from Docker's own repository, the QEMU guest agent (so Proxmox can shut it down cleanly), and a firewall that lets only the Proxmox host, where the tunnel comes out, open SSH or adb. Nothing is published on the server's public address, and the server's other guests cannot reach the emulator.

To change the emulator files, edit them here and copy them to the guest, then rebuild there:

```bash
scp Dockerfile compose.yml start.sh guest-setup.sh android:android-vm/
ssh android 'cd android-vm && docker compose up -d --build'
```

To rebuild the VM: create it with `qm` from Debian's `generic` cloud image (its checksum checked against Debian's `SHA512SUMS`) with the settings above, cloud-init user `ryan`, your public key and the fixed address; exclude it from `pbs-guests`; run `guest-setup.sh`; copy the files above and the adb key into the guest (`~/.local/share/android-vm/adb`); then `docker compose up -d --build`.

## What is retained

The AVD (`pixel`, Pixel 7 profile, 6 GiB guest RAM, 4 cores, 32 GiB data partition) lives in the `android-vm_avd` volume inside the VM and is created only on first start. Recreating the container never wipes it. Installed apps and their data survive container and VM restarts (checked December 17, 2026); a Google sign-in is kept the same way. The AVD copied from WSL had no Google account, so the device needs a one-time sign-in, which needs a way to see and use its screen (for example scrcpy over the same adb connection). Delete the volume only to deliberately start from a clean device.

An existing AVD's data partition cannot be grown: it is encrypted, and the Play image does not allow root. Size a new one generously, and leave the VM's disk room for it: the emulator needs 1.2 times the partition size free before it creates one.

The adb key in `~/.local/share/android-vm/adb` (directory mode 700, also copied into the guest at the same path) must stay stable: the device trusts the key present on its first boot and stores that trust on its data partition. If the key is lost or replaced, every client shows `unauthorized` and the fix is wiping the device data (deleting the volume).

The device in use was created on the VM on December 17, 2026. The device that ran in WSL until then (8 GiB data partition, 95% full, no Google account) was deleted that day, in WSL and on the VM; only its adb key was kept.

## Limits and why

- The container is capped at 10 GiB of the VM's 12, so a runaway emulator cannot make the VM unreachable. Software rendering may use every core; the VM's low CPU weight keeps the server's other guests ahead of it.
- `-crash-report-mode never`: an unattended crash-consent prompt previously blocked boots.
- `-no-snapshot`: every start is a cold boot, so no saved state hides a restart.
- A boot watchdog in `start.sh`: about once in 15 cold boots, Android stopped partway through booting and never recovered (cause unknown). If boot has not completed in three minutes, the container restarts, so an unlucky start takes about four minutes instead of 45 seconds.

## Gotchas

- `sys.boot_completed=1` does not mean the UI is ready. A cold boot can still show a SystemUI "isn't responding" dialog while it settles; wait, close it once, and do not count it as an app regression.
- The emulator reaches the internet from the server's data centre, not from home. It cannot reach devices on the home network, and Google may ask to verify a sign-in from there. Services in WSL (such as Metro or a dev server) are reached through `adb reverse tcp:<port> tcp:<port>` from an adb server in WSL; inside the emulator, `10.0.2.2` is the container in the VM, not WSL.
- An adb server in WSL also lists the emulator as `emulator-5554`, because it probes local port 5555. Use `-s 127.0.0.1:5555`. A connection left `offline` after a restart needs `adb disconnect 127.0.0.1:5555` and a new `adb connect`.
- `uiautomator dump` can fail and leave an older XML file behind. Use a new filename each time and require fresh, nonempty output.
- Require a nonempty PNG before trusting `adb exec-out screencap -p` output.
