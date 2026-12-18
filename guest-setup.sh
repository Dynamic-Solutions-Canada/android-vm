#!/usr/bin/env bash
# Prepare the `android` VM (Debian 13 cloud image on Proxmox) to run the emulator container. Safe to
# re-run. From WSL, with the tunnel open:
#   ssh android 'bash -s' < /development/android-vm/guest-setup.sh
set -euo pipefail

# Phase 1: Docker from its own repository (current releases), and the guest agent, which lets
# Proxmox shut the VM down cleanly.
export DEBIAN_FRONTEND=noninteractive
sudo apt-get update -q
sudo apt-get install -y -q ca-certificates curl qemu-guest-agent nftables
sudo curl -fsSL -o /etc/apt/keyrings/docker.asc https://download.docker.com/linux/debian/gpg
sudo tee /etc/apt/sources.list.d/docker.sources >/dev/null <<SOURCES
Types: deb
URIs: https://download.docker.com/linux/debian
Suites: $(. /etc/os-release && echo "$VERSION_CODENAME")
Components: stable
Architectures: amd64
Signed-By: /etc/apt/keyrings/docker.asc
SOURCES
sudo apt-get update -q
sudo apt-get install -y -q docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo usermod -aG docker "$USER"
sudo systemctl start qemu-guest-agent

# Phase 2: only the Proxmox host (where the SSH tunnel comes out) may open SSH or adb. The raw
# priority runs before Docker's own rules, which would otherwise let a published port through. No
# `flush ruleset`, because that would delete Docker's rules on a reload.
sudo tee /etc/nftables.conf >/dev/null <<'RULES'
#!/usr/sbin/nft -f
table inet tunnel_only
delete table inet tunnel_only
table inet tunnel_only {
    chain prerouting {
        type filter hook prerouting priority raw; policy accept;
        iifname "eth0" meta nfproto ipv4 ip saddr != 10.77.0.1 tcp dport { 22, 5555 } drop
        iifname "eth0" meta nfproto ipv6 tcp dport { 22, 5555 } drop
    }
}
RULES
sudo systemctl enable nftables
sudo systemctl restart nftables

# Phase 3: where compose.yml expects the adb key, and the folder the emulator files are copied to.
mkdir -p "$HOME/android-vm"
install -d -m 700 "$HOME/.local/share/android-vm/adb"
docker --version
