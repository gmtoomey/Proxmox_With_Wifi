# Proxmox_With_Wi-Fi
## Overview: Create a Proxmox server connected via  Wi-Fi

Proxmox Virtual Environment does not come with Wi-Fi support out-of-the-box. In this guide we add Wi-Fi to Proxmox using regular linux routing rather than Network Address Translation, to connect to an upstream Wi-Fi router.

DHCP is supported allowing both the Proxmox server and Virtual Machines to obtain addresses from the router. 

VMs can export Samba shares and browse shares on other machines. This does not replace `wsdd` or `wsdd2`; they needed like any regular Samba installation.

Other common Linux features like ssh and NFS work without alteration.

# Caveats

This setup works with _my_ Wi-Fi router but may not work with _your_ Wi-Fi router.

A Wi-Fi client can't be bridged at layer 2 unless the access point supports 4-address mode, so this is proxy-ARP routing and not a true bridge.

## Wi-Fi Router compatibility

The Wi-Fi router should support relayed DHCP. The router sees multiple IP addresses tied to a single MAC address. DCHP will not work if your upstream router ignores relayed DHCP or drops traffic whose MAC doesn't match its lease table. The workaround is use static addresses rather than DHCP.

Your router may not be be compatible with proxy-ARP routing, in which case this system will not work.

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
| Wi-Fi router/ upstream Wi-Fi router | Upstream router your Proxmox server connects to via Wi-Fi |
| Wi-Fi device | Wi-Fi hardware connected to Proxmox server, via PCI, M.2, USB etc. |
| VM | Proxmox virtual machine  |

# Prerequisites

The basic requirements are an x86 computer, Proxmox 9.3 or above, a Wi-Fi adapter, and a Wi-Fi router. A temporary internet connection is needed via ethernet or cell phone tethering.

## Wi-Fi Devices for Proxmox 9.3 / Kernel 7.0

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

Substitute `<wlp2s0>` with your Wi-Fi interface name. Choose your own address, netmask, gateway. **Do not give `vmbr0` an IP address**' this will be done for you later.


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


### Bring up Wi-Fi interface and test connectivity: 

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


# Network Diagram 

<p align="center">
  <img src="./images/NetworkDiagram.png" alt="Network Diagram" width="800">
</p>

# Software


The Wi-Fi router must support relayed DHCP.

First we create a Wi-Fi connection from the Proxmox server to the upstream router. '/etc/network/interfaces' without an IP for `vmbr0`. So the Wi-Fi device has its own IP and `vmr0` does not have an IP. 

Next proxmox-wifi-bridge.sh is run and creates five services:


| Service | Daemon| Operation|
| --- | --- | --- |
| wifi-vmbr-bridge.service | [parprouted](https://manpages.debian.org/trixie/parprouted/parprouted.8.en.html) | Main control script. No NAT, proxy-ARP routing between Wi-Fi and `vmbr0`. Waits until the Wi-Fi interface comes up, then sets up: packet forwarding, IP for `vmbr0`, routing rules, rules for dhcp-helper. Finally calls  parprouted for transparent IPv4 (Layer 3) proxy ARP bridging between the Wi-Fi network and `vmbr0`.  |
| dhcp-helper.service | [dhcp-helper](https://manpages.debian.org/trixie/dhcp-helper/dhcp-helper.8.en.html) |  Forwards DHCP broadcast requests between Wi-Fi device and `vmbr0` |
| wsd-relay.service | [udpbroadcastrelay](https://github.com/gmtoomey/udpbroadcastrelay)<br>multicast 239.255.255.250<br>port 3702| Relay WS-Discovery multicast between `vmbr0` and Wi-Fi |
| llmnr-relay.service | [udpbroadcastrelay](https://github.com/gmtoomey/udpbroadcastrelay)<br>multicast 224.0.0.252<br>port 5355| LLMNR relay (lets Windows resolve \\\\HOSTNAME for VMs behind the bridge) |
| mdns-relay.service | [udpbroadcastrelay](https://github.com/gmtoomey/udpbroadcastrelay)<br>multicast 224.0.0.251<br>port 5353|  mDNS relay (lets Avahi/Linux file managers see SMB hosts behind the bridge) |
