#!/bin/bash
# proxmox-wifi-bridge.sh - share a Proxmox host's Wi-Fi uplink to virtual bridge vmbr0 WITHOUT NAT.
# Copyright (C) 2025 Gregory Toomey
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.
#
# proxmox-wifi-bridge.sh: share the host's Wi-Fi uplink to vmbr0 WITHOUT NAT. Calls:
#   - parprouted   : proxy-ARP routing between vmbr0 and Wi-Fi
#   - dhcp-helper  : relays VM DHCP requests to the upstream router
#   - udpbroadcastrelay (optional) : relays WS-Discovery/LLMNR/mDNS so shares and names are discoverable
#
# Run AFTER editing /etc/network/interfaces so vmbr0 has no IPv4 address
# (iface vmbr0 inet manual) and running `ifreload -a`.
#
# Usage:  sudo ./proxmox-wifi-bridge.sh
# Optional overrides: WIFI=wlp2s0 VMBR=vmbr0

set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run as root."; exit 1; }

WIFI="${WIFI:-wlp2s0}"
VMBR="${VMBR:-vmbr0}"

[ -d "/sys/class/net/$WIFI" ] || { echo "Interface $WIFI not found."; exit 1; }
[ -d "/sys/class/net/$VMBR" ]  || { echo "Interface $VMBR not found."; exit 1; }

# vmbr0 must not keep its own address inside the Wi-Fi subnet (overlapping routes).
if ip -4 -o addr show dev "$VMBR" | awk '{print $4}' | grep -qv '/32$'; then
  echo "ERROR: $VMBR still has an IPv4 address:"
  ip -4 -o addr show dev "$VMBR"
  echo "Edit /etc/network/interfaces so vmbr0 is 'iface vmbr0 inet manual' (no address),"
  echo "run 'ifreload -a', then re-run this script."
  exit 1
fi

# udpbroadcastrelay is optional: without it the multicast relay services are skipped
RELAYS=""
if [ -x /usr/local/sbin/udpbroadcastrelay ]; then
  RELAYS="wsd-relay llmnr-relay mdns-relay"
else
  echo "NOTE: /usr/local/sbin/udpbroadcastrelay not found; skipping wsd-relay, llmnr-relay and mdns-relay."
  rm -f /etc/systemd/system/wsd-relay.service /etc/systemd/system/llmnr-relay.service /etc/systemd/system/mdns-relay.service
fi
for p in parprouted dhcp-helper; do
  dpkg -s "$p" >/dev/null 2>&1 || { echo "Package $p not installed."; exit 1; }
done

# ---------- Forwarding (no NAT anywhere) ----------
cat > /etc/sysctl.d/99-wifi-vmbr-bridge.conf <<EOF
net.ipv4.ip_forward=1
net.ipv4.conf.all.rp_filter=2
net.ipv4.conf.default.rp_filter=2
EOF
sysctl --system >/dev/null

# ---------- Proxy-ARP routing service ----------
cat > /etc/default/wifi-vmbr-bridge <<EOF
WIFI=$WIFI
VMBR=$VMBR
EOF

cat > /usr/local/sbin/wifi-vmbr-bridge.sh <<'EOF'
#!/bin/sh
# shellcheck disable=SC1091
. /etc/default/wifi-vmbr-bridge
IP=""
for i in $(seq 1 60); do
  IP=$(ip -4 -o addr show dev "$WIFI" | awk '{print $4}' | cut -d/ -f1 | head -n1)
  [ -n "$IP" ] && break
  sleep 1
done
[ -z "$IP" ] && exit 1
ip link set "$VMBR" up
# Let multicast (WS-Discovery) reach every VM port on the bridge
[ -w "/sys/class/net/$VMBR/bridge/multicast_snooping" ] && echo 0 > "/sys/class/net/$VMBR/bridge/multicast_snooping"
# Per-interface forwarding on the bridge can be 0 even when ip_forward=1; without it the host drops VM traffic
echo 1 > "/proc/sys/net/ipv4/conf/$VMBR/forwarding"
ip addr replace "$IP/32" dev "$VMBR"
# Send dhcp-helper's replies to clients (UDP 67 -> 68) out the bridge, not the Wi-Fi
NET=$(ip -4 route show dev "$WIFI" proto kernel scope link | awk '{print $1}' | head -n1)
[ -z "$NET" ] && { echo "No connected subnet found on $WIFI" >&2; exit 1; }
ip route replace "$NET" dev "$VMBR" table 100
while ip rule del pref 100 2>/dev/null; do :; done
ip rule add pref 100 ipproto udp sport 67 dport 68 lookup 100
exec /usr/sbin/parprouted "$VMBR" "$WIFI"
EOF
chmod +x /usr/local/sbin/wifi-vmbr-bridge.sh

cat > /etc/systemd/system/wifi-vmbr-bridge.service <<'EOF'
[Unit]
Description=Proxy-ARP routing between vmbr0 and Wi-Fi (no NAT)
After=networking.service network-online.target
Wants=network-online.target

[Service]
Type=forking
GuessMainPID=yes
TimeoutStartSec=120
ExecStart=/usr/local/sbin/wifi-vmbr-bridge.sh
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

# ---------- DHCP relay (VMs -> upstream router) ----------
cat > /etc/default/dhcp-helper <<EOF
DHCPHELPER_OPTS="-b $WIFI -i $VMBR"
EOF

mkdir -p /etc/systemd/system/dhcp-helper.service.d
cat > /etc/systemd/system/dhcp-helper.service.d/override.conf <<'EOF'
[Unit]
After=wifi-vmbr-bridge.service
Wants=wifi-vmbr-bridge.service
StartLimitIntervalSec=0

[Service]
Restart=on-failure
RestartSec=5
EOF

if [ -n "$RELAYS" ]; then
# ---------- WS-Discovery relay ----------
cat > /etc/systemd/system/wsd-relay.service <<EOF
[Unit]
Description=Relay WS-Discovery multicast between $VMBR and Wi-Fi
After=wifi-vmbr-bridge.service
Wants=wifi-vmbr-bridge.service

[Service]
ExecStart=/usr/local/sbin/udpbroadcastrelay --id 1 --port 3702 --dev $VMBR --dev $WIFI --multicast 239.255.255.250
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

# ---------- LLMNR relay (lets Windows resolve \\HOSTNAME for VMs behind the bridge) ----------
cat > /etc/systemd/system/llmnr-relay.service <<EOF
[Unit]
Description=Relay LLMNR multicast between $VMBR and Wi-Fi
After=wifi-vmbr-bridge.service
Wants=wifi-vmbr-bridge.service

[Service]
ExecStart=/usr/local/sbin/udpbroadcastrelay --id 2 --port 5355 --dev $VMBR --dev $WIFI --multicast 224.0.0.252
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

# ---------- mDNS relay (lets Avahi/Linux file managers see SMB hosts behind the bridge) ----------
cat > /etc/systemd/system/mdns-relay.service <<EOF
[Unit]
Description=Relay mDNS multicast between $VMBR and Wi-Fi
After=wifi-vmbr-bridge.service
Wants=wifi-vmbr-bridge.service

[Service]
ExecStart=/usr/local/sbin/udpbroadcastrelay --id 3 --port 5353 --dev $VMBR --dev $WIFI --multicast 224.0.0.251
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
fi

systemctl daemon-reload
systemctl enable wifi-vmbr-bridge.service dhcp-helper.service $(for r in $RELAYS; do echo $r.service; done)
systemctl restart wifi-vmbr-bridge.service
sleep 5
systemctl restart dhcp-helper.service
for r in $RELAYS; do systemctl restart "$r.service"; done
sleep 2

echo
echo "=== Status ==="
systemctl --no-pager --lines=3 status wifi-vmbr-bridge dhcp-helper $RELAYS || true
echo
ip -4 addr show dev "$VMBR"
echo
echo "Next: give the Wi-Fi MAC a DHCP reservation on the router, check the Proxmox"
echo "firewall is off for this bridge, start a VM on $VMBR set to DHCP, and reboot once"
echo "to confirm everything comes up in order."
