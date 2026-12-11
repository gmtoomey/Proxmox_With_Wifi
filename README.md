# Proxmox With Wi-Fi Project
## Overview: Create a Proxmox server connected via  Wi-Fi

Proxmox Virtual Environment does not come with Wi-Fi support out-of-the-box. In this guide we add Wi-Fi to Proxmox using regular linux routing rather than Network Address Translation, to connect to an upstream Wi-Fi router.

DHCP is supported allowing both the Proxmox server and Virtual Machines to obtain addresses from the router. 

VMs can export Samba shares and browse shares on other machines. This does not replace `wsdd` or `wsdd2`; they needed like any regular Samba installation.

Other common Linux features like ssh and NFS work without alteration.

Please read this entire document before you implement this yourself.

# Caveats

This setup works with _my_ Wi-Fi router but may not work with _your_ Wi-Fi router. Some routers have services locked down.

A Wi-Fi client can't be bridged at layer 2 unless the access point supports 4-address mode, so this is proxy-ARP routing and not a true bridge.

## Wi-Fi Router compatibility

| Technique | Compatibility | Comment |
| --- | --- |  --- |
| proxy-ARP routing | Mandatory | Some home routers are locked down and this may not work.<br> For most Wi-Fi routers it will work. |
| relayed DHCP | Non-mandatory | If this does not work use static addresses rather than DHCP.<br> The Wi-Fi router should support relayed DHCP. The router sees multiple IP addresses tied to a single MAC address. DCHP will not work if your upstream router ignores relayed DHCP or drops traffic whose MAC doesn't match its lease table. |

Client isolation on the router will break routing. Firewalls may break routing.

## Security

There are the usual security issues. Proxmox and the VMs become visible on the Wi-Fi network so ensure password and other security is in place. 

Samba shares should be password protected. Relaying LLMNR and mDNS across segments widens the spoofing surface, so consider disabling these services.

parprouted is IPv4 only. Don't expect this to work with IPv6.

## Rebooting

The Proxmox host IP should be the same between reboots. Use DHCP or a static IP to ensure this. If the IP changes rerun `wifi-vmbr-bridge.sh`.

# Glossary

| Term | Meaning |
| --- | --- |
| NAT | Network Address Translation. Not used here. |
| parprouted |  Standard software that allows transparent IPv4 (Layer 3) proxy ARP bridging across network interfaces  |
| dhcp-helper | Standard software that allows relays VM DHCP requests to the upstream router |
| LLMNR | Link-Local Multicast Name Resolution (LLMNR) is a local-network protocol (defined in RFC 4795) that lets devices on the same local link resolve hostnames to IP addresses without a DNS server. Used by Microsoft Windows. |
| MAC | MAC (Media Access Control) is a unique hardware identifier assigned to a device's network interface. Each Proxmox VM has its own MAC. |
| mDNS | Multicast DNS (mDNS) is a zero-configuration networking protocol that lets devices on a local network find each other and resolve .local hostnames to IP addresses without a central DNS server. Used by Microsoft Windows. |
| proxy ARP | Proxy ARP is a technique where a router or gateway answers an Address Resolution Protocol (ARP) request for an IP address outside the local broadcast domain using its own MAC address. |
| udpbroadcastrelay | Modified software that  listens for UDP broadcast or multicast packets on a specified port and re-transmits them across other network interfaces. Used to relays WS-Discovery so Windows can see Samba shares |
| Samba | Software that implements the  Server Message Block (SMB) protocol for file access & authentication   |
| Wi-Fi router/ upstream Wi-Fi router | Router your Proxmox server connects to via Wi-Fi |
| Wi-Fi device | Wi-Fi hardware connected to Proxmox server, via PCI, M.2, USB etc. |
| VM | Proxmox virtual machine  |

# Prerequisites

The basic requirements are an x86 computer, Proxmox 9.3 or above, a Wi-Fi adapter, and a Wi-Fi router. A temporary internet connection is needed via ethernet or cell phone tethering.

## Wi-Fi Devices for Proxmox 9.3 / Kernel 7.X

Proxmox VE 9.3 uses a  7.X Linux kernel with in-tree Linux kernel drivers for modern Wi-Fi 6, Wi-Fi 7 and earlier devices. Many modern PCIe, M.2, and USB wireless adapters are directly supported, with firmware for these devices is included in [pve-firmware](https://pve.proxmox.com/wiki/Firmware_Updates)


### Verified Wi-Fi devices

This setup has been verified to work with Intel Dual Band Wireless-AC 8260 (in a laptop) and MediaTek MT7921AU (unbranded Wi-Fi 6 AX1800 dual band USB adapter).

### Expected to work

This is what Kernel 7.X is supposed to support but is not verified. Firmware may be needed for some chipsets.

| Manufacturer | Driver | Chipsets |
| --- | --- | --- |
| Intel | iwlwifi | Most Intel PCIe and M.2 cards work natively, including the AX200 , AX20, AX210, AX211, BE200, BE202, and older AC 7260/8260/9260 series. |
| MediaTek | mt76/ mt7921e/ mt7921u/ mt7925 | Wi-Fi 6, 6E, and 7 chipsets—such as the MT7921, MT7922, MT7925, and USB MT7612U. |
| Qualcomm Atheros | ath9k/ ath10k/ ath11k/ ath12k   | Older 802.11n (ath9k, which requires no external firmware) and newer Wi-Fi 5/6/7 chipsets (QCA6174, QCA988x, WCN6855, WCN7850) work without extra driver compilation. |
| Realtek | rtw88/ rtw89/ rtl8xxxu | Chipsets like RTL8821CE, RTL8822CE, RTL8852AE/BE/CE, and RTL8922AE. | 

# Installation

Even though Proxmox 9.3 has Wi-Fi driver support, the default install lacks one important piece of software `wpasupplicant`.

First we install Proxmox. Then we use either a temporary Ethernet connection, or temporary usb Wi-Fi tethering, to obtain an internet commection.

## Installation Part 1. Install Proxmox.

See [Proxmox installation instructions](https://www.proxmox.com/en/products/proxmox-virtual-environment/get-started).


##  Installation Part 2. Get temporary internet access

Either use an Ethernet port, or a USB cable connected to a cell phone, to obtain temporary internet access. Bother methods expect DHCP

### Option 1: Temporary connection Ethernet

Method 1: The first method is easiest. Just connect an Ethernet cable from your router to your Proxmox machine. Your should obtain an IP  straight away via DHCP.

Check internet access:

```bash
ip -br a
ping -c3 google.com
```
### Option 2: Temporary connection cell phone tethering

Plug in & enable tethering: Connect your phone via USB. On Android, enable USB tethering (usually using mobile data rather than bridged Wi-Fi). On iPhone, tap Trust on the prompt so iOS tethers automatically.

Find the interface: Look for the new USB network interface (often `usb0` or `enx...`)

```bash
# All commands need to be run as root
ip -br a
```

```bash
ip link set <interface> up
dhclient <interface>
```

Check internet access:

```bash
ip -br a
ping -c3 google.com
```

## Installation Part 3. Install `wpasupplicant` and get Wi-Fi working

Install necessary software.

```bash
apt update
apt install -y wpasupplicant wireless-tools iw parprouted dhcp-helper vim
```

### Remove temporary internet access

Remove the Ethernet cable or USB tethering cable.

### Determine Wi-Fi interface name

```bash
# Note the Wi-Fi interface name, e.g. wlan0 or wlx<mac> for P/PCIe or wlp<bus>s<slot> for USB
iw dev | awk '$1=="Interface"{print $2}'   # show wireless devices
ip -br a                                   # show all devices
```

### Configure `/etc/wpa_supplicant/wpa_supplicant.conf`

Substitute <YourSSID> and <YourPassword> with relevant values.

```text
wpa_passphrase "<YourSSID>" "<YourPassword>" > /etc/wpa_supplicant/wpa_supplicant.conf
```
### Backup `/etc/network/interfaces`

```bash
cp /etc/network/interfaces /etc/network/interfaces.backup
```

## Configure `/etc/network/interfaces`

Use a text editor like vim or nano to set up `/etc/network/interfaces`.

### Option 1: DHCP

Substitute `<wlp2s0>` with your Wi-Fi interface name. **Do not give `vmbr0` an IP address**' this will be done for you later.

As root edit `/etc/network/interfaces`:

```text
auto lo
iface lo inet loopback

iface nic0 inet manual

auto  <wlp2s0>
iface <wlp2s0> inet dhcp
    wpa-conf /etc/wpa_supplicant/wpa_supplicant.conf

auto vmbr0
iface vmbr0 inet static
        bridge-ports none
        bridge-stp off
        bridge-fd 0
        hwaddress 02:00:00:63:00:01
```

### Option 2: Static IP

Substitute `<wlp2s0>` with your Wi-Fi interface name. Choose your own `address`, `netmask`, `gateway`, `dns-nameservers`. **Do not give `vmbr0` an IP address**' this will be done for you later.


```text
auto lo
iface lo inet loopback

iface nic0 inet manual

auto  <wlp2s0>
iface <wlp2s0> inet static
    address 192.168.1.50
    netmask 255.255.255.0
    gateway 192.168.1.1
    dns-nameservers 1.1.1.1 8.8.8.8
    wpa-conf /etc/wpa_supplicant/wpa_supplicant.conf

auto vmbr0
iface vmbr0 inet static
        bridge-ports none
        bridge-stp off
        bridge-fd 0
        hwaddress 02:00:00:63:00:01
```

### Bring up USB Wi-Fi interface and test connectivity: 

```bash
ifup <wlp2s0> # Use your Wi-Fi interface name here
ping -c 4 proxmox.com
```

## Installation Part 4. Install `udpbroadcastrelay`

### Optional install `udpbroadcastrelay` (for exporting Samba shares or browsing shares on other machines)

**Note: You still need to install `wsdd` or `wsdd2` on your virtual machine if you run Samba.**

```bash
apt install -y git build-essential
git clone https://github.com/gmtoomey/udpbroadcastrelay
cd udpbroadcastrelay
ls
make || gcc -O2 -o udpbroadcastrelay udpbroadcastrelay.c
install -m 755 udpbroadcastrelay /usr/local/sbin/
```


## Installation Part 5. Download and run `proxmox-wifi-bridge.sh`

The main game. Run `proxmox-wifi-bridge.sh` and install services. <vmbr0> will be given an IP address.

```bash
curl -O https://raw.githubusercontent.com/gmtoomey/Proxmox_With_Wifi/refs/heads/main/proxmox-wifi-bridge.sh
chmod +x ./proxmox-wifi-bridge.sh
./proxmox-wifi-bridge.sh
```

## Installation Part 6. Post installation tests

```bash
ip -br a # Wi-Fi device should have an IP, and vmbr0 should have the same IP with a /32 subnet mask
ip route show table 100 # Expect <IP>/<subnet> dev vmbr0 scope link linkdown 
ip rule show # Expect: 100:    from all ipproto udp sport 67 dport 68 lookup 100
systemctl status --no-pager wifi-vmbr-bridge.service dhcp-helper.service  # main services
systemctl status --no-pager wsd-relay.service llmnr-relay.service mdns-relay.service # optional Samba services
```

## Configuring VMs

If you want to use a static address, uses your VM's interface to set up IP/subnet mask, gatewat and name servers. Use the Proxmox host's IP as the gateway.

If use use DHCP then DHCP requests will be relayed to the upstream Wi-Fi router. If DHCP does not work then use a static address.

For Samba install the usual  `wsdd` or `wsdd2` as recommended by your distribution.

## Disabling Services

You may want to disable Samba services

```bash
systemctl disable wsd-relay.service llmnr-relay.service mdns-relay.service
```

# Theory of Operation

## Why not a bridge?

The obvious way to give VMs on a Proxmox host access to the LAN is to put the host's network card in the VM bridge (`vmbr0`). That works with a cable. It does not work with Wi-Fi, so this project routes instead. The service names say "bridge" because the result behaves like one for the VMs, not because it is a true Layer 2 bridge.

### Why a Wi-Fi card can't be a bridge port

A bridge passes frames along unchanged, so a frame from a VM leaves the host with the **VM's** MAC address as its source. A Wi-Fi access point only accepts frames from stations that have associated with it, and the only station here is the host's Wi-Fi card. Frames carrying any other source MAC are typically rejected. The [Proxmox wiki](https://pve.proxmox.com/wiki/WLAN) puts it this way: most access points "will reject frames that have a source address that didn't authenticate with the AP." Traffic coming back has the mirror-image problem: the access point generally has no associated station to deliver a frame addressed to the VM's MAC.

Linux also tends to refuse to add a Wi-Fi client interface to a bridge [unless 4-address mode is switched on](https://unix.stackexchange.com/questions/444960/why-cant-we-easily-bridge-over-a-wireless-nic).

### The usual workarounds

| Approach | What it needs | Trade-off |
|---|---|---|
| Wired Ethernet | A cable to the router or a switch | The best answer when it is possible. Proxmox itself advises avoiding Wi-Fi where you can. |
| NAT (masquerade) | Nothing from the router | VMs sit on a private subnet behind the host, so they are not reachable from the LAN without port forwards, and broadcast discovery does not cross. |
| 4-address (WDS) mode | Support in both the Wi-Fi driver and the access point | Gives a true bridge, but the Proxmox wiki calls it "hit or miss", and many consumer routers do not offer it. |
| `ebtables` MAC rewriting | Extra rules on the host | Rewrites the source MAC so the access point accepts the frames. The Proxmox wiki points to a Debian guide. Not tested by this project. |
| Separate subnet and a static route | A router that accepts static routes and also NATs the extra subnet | VMs live on a second subnet and need their own DHCP server or static IPs. Not tested by this project. |
| **Proxy-ARP routing (this project)** | A router that answers relayed DHCP | VMs get real addresses from the router's own subnet, with no NAT. See below. |

### What this project does instead

<p align="center">
Addresses in the diagram are examples.
</p>

<p align="center">
  <img src="./images/NetworkDiagram.png" alt="Network Diagram" width="80%">
</p>


1. The host joins the router with its Wi-Fi card's own MAC. That is the only MAC the router ever sees on Wi-Fi.
2. `parprouted` watches ARP on both sides. When a VM appears on `vmbr0`, it adds a `/32` route for that VM and answers ARP for it on the Wi-Fi side using the host's MAC. The router and other Wi-Fi clients therefore send the VM's traffic to the host, which the access point allows.
3. The host forwards packets between Wi-Fi and `vmbr0` at Layer 3. IP addresses are untouched, so there is no NAT. On the Wi-Fi side every packet leaves with the host's MAC.
4. A VM's DHCP broadcast cannot cross a router, so `dhcp-helper` relays it to the router. The router hands the VM a lease from its own pool, so the VM lands in the router's subnet. A policy rule sends the router's replies (UDP 67 to 68) out through `vmbr0`, because the host has not yet learned a route to a VM that has no address.
5. Broadcast and multicast discovery does not cross a router either. The optional `udpbroadcastrelay` services copy WS-Discovery, LLMNR and mDNS in both directions, so Windows and Linux file managers can find shares on the VMs.

### What you give up

- The router sees every VM behind the host's one MAC address. Per-VM DHCP reservations still work, because the relay passes the VM's own MAC to the router, but anything the router does by MAC address applies to the host as a whole.
- IPv4 only.
- Anything that depends on Layer 2 broadcasts, such as Wake-on-LAN, will not cross unless you relay it yourself. This is expected from how routing works and has not been tested here.
- Other relays on the same Wi-Fi network can interfere. During testing, a second machine running `dhcp-helper` without `-i` re-relayed every request, with the hop count climbing, and the router sent duplicate replies. A device proxying ARP can also claim your VMs' addresses. Two hosts both running this project on one network were not tested.

# `proxmox-wifi-bridge.sh` services


| Service | Daemon| Operation|
| --- | --- | --- |
| wifi-vmbr-bridge.service | [parprouted](https://manpages.debian.org/trixie/parprouted/parprouted.8.en.html) | Main control script. No NAT, proxy-ARP routing between Wi-Fi and `vmbr0`. Waits until the Wi-Fi interface comes up, then sets up: packet forwarding, IP for `vmbr0`, routing rules, rules for dhcp-helper. Finally calls  parprouted for transparent IPv4 (Layer 3) proxy ARP bridging between the Wi-Fi network and `vmbr0`.  |
| dhcp-helper.service | [dhcp-helper](https://manpages.debian.org/trixie/dhcp-helper/dhcp-helper.8.en.html) |  Forwards DHCP broadcast requests between Wi-Fi device and `vmbr0` |
| wsd-relay.service | [udpbroadcastrelay](https://github.com/gmtoomey/udpbroadcastrelay)<br>multicast 239.255.255.250<br>port 3702| Relay WS-Discovery multicast between `vmbr0` and Wi-Fi |
| llmnr-relay.service | [udpbroadcastrelay](https://github.com/gmtoomey/udpbroadcastrelay)<br>multicast 224.0.0.252<br>port 5355| LLMNR relay (lets Windows resolve \\\\HOSTNAME for VMs behind the bridge) |
| mdns-relay.service | [udpbroadcastrelay](https://github.com/gmtoomey/udpbroadcastrelay)<br>multicast 224.0.0.251<br>port 5353|  mDNS relay (lets Avahi/Linux file managers see SMB hosts behind the bridge) |


---
&copy; 2026 Gregory Toomey. All rights reserved.
