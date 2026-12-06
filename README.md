# Proxmox_With_Wifi
## Overview: Create a Proxmox server connected via  Wifi

Proxmox Virtual Environment does not come with wifi support out-of-the-box. In this guide we add wifi to Proxmox using regular linux routing rather than Network Address Translation, to connect  to an upstream wifi router.

DHCP is supported allowing bother the Proxmox server and Virtual Machines to obtain addresses from the router. 

VMs can export Samba shares and browse shares on other machines. Note this does not replace `wsdd` or `wsdd2`; they needed like any regular Samba installation.

Other common linux features like ssh and NFS work without alteration.

# Caveats

## Routing - what works for me may not work for you

This configuration works with my Netcomm wifi router but may not work with your wifi router. The wifi router sees multiple IP addresses tied to a single MAC address and may ignore relayed DHCP or drop traffic whose MAC doesn't match its lease table and not work. Client isolation on the router will break routing. The `wifi-vmbr-bridge.sh` script uses proxy-ARP routing and is not a true bridge.

Having said that, it will probably work with modern home routers.


## Security

There are the usual security issues. Proxmox and the VMs become visible on the wifi network so ensure password and other security is in place. 

Samba shares should be password protected. Relaying LLMNR and mDNS across segments widens the spoofing surface, so consider disabling these services.

parprouted is IPv4 only. Don't expect this to work with IPv6.

## Rebooting

The IP of the proxmox host must be kept the same between reboots. The  `wifi-vmbr-bridge.sh` script is generally run once and sets up routing with the host IP at that time.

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
| Wifi router/ upstream wifi router | Upstream router your Proxmox server connects to via wifi |
| Wifi device | Wifi hardware connected to Proxmox server, via PCI, M.2, USB etc. |
| VM | Proxmox virtual machine  |

# Prerequisites

The basic requirements are an x86 computer, Proxmox 9.3 or above, a wifi adapter, and a wifi router. A temporary internet connection is needed via ethernet or cell phone tethering.

## Wifi Devices for Proxmox 9.3 / Kermel 7.0

Proxmox VE 9.3 uses a  7.X Linux kernel with in-tree Linux kernel drivers for modern Wifi 6, Wifi 7 and earlier devices. Many modern PCIe, M.2, and USB wireless adapters are directly supported, with firmware for these devices is included in [pve-firmware](https://pve.proxmox.com/wiki/Firmware_Updates)


### Verified wifi devices

This setup has been verified to work with Intel Dual Band Wireless-AC 8260 (in a laptop) and MediaTek MT7921AU (unbranded Wifi 6 AX1800 dual band USB adapter).

### Expected to work

This is what Kernel 7.X is supposed to support but is not verified. Firmware may be needed for some chipsets.

| Manufacturer | Driver | Chipsets |
| --- | --- | --- |
| Intel | iwlwifi | Most Intel PCIe and M.2 cards work natively, including the AX200 , AX20, AX210, AX211, BE200, BE202, and older AC 7260/8260/9260 series. |
| MediaTek | mt76/ mt7921e/ mt7921u/ mt7925 | Wi-Fi 6, 6E, and 7 chipsets—such as the MT7921, MT7922, MT7925, and USB MT7612U. |
| Qualcomm Atheros | ath9k/ ath10k/ ath11k/ ath12k   | Older 802.11n (ath9k, which requires no external firmware) and newer Wi-Fi 5/6/7 chipsets (QCA6174, QCA988x, WCN6855, WCN7850) work without extra driver compilation. |
| Realtek | rtw88/ rtw89/ rtl8xxxu | Chipsets like RTL8821CE, RTL8822CE, RTL8852AE/BE/CE, and RTL8922AE. | 

# Installation

Even though Proxmox 9.3 has wifi driver support, the default install lacks one important piece of software `wpasupplicant`.

First we install Proxmox. Then we use either a temporary Ethernet connection, or temporary usb wifi tethering, to obtain an internet commection.

## Installation Part 1. Install Proxmox.

See [Proxmox installation instructions](https://www.proxmox.com/en/products/proxmox-virtual-environment/get-started).


##  Installation Part 2. Get temporary internet access

Either use an Ethernet port, or a USB cable connected to a cell phone, to obtain temporary internet access. Bother methods expect DHCP

### Option 1: Temporary connection Ethernet

Method 1: The first method is easiest. Just connect an Ethernet cable from your router to your Proxmox machine. Your should obtain an IP  straight away.

### Option 2: Temporary connection cell phone tethering

Plug in & enable tethering: Connect your phone via USB. On Android, enable USB tethering (usually using mobile data rather than bridged Wi-Fi). On iPhone, tap Trust on the prompt so iOS tethers automatically.

Find the interface: Look for the new USB network interface (often `usb0` or `enx...`)

As root:
```
ip -br a
```

As root:
```
ip link set <interface> up
dhclient <interface>
```

Check internet access:

```
ip -br a
ping -c3 google.com
```

## Installation Part 3. Install `wpasupplicant` and get wifi working

Install necessary software.

```
apt update
apt install -y wpasupplicant wireless-tools iw parprouted dhcp-helper vim
```

### Remove temporary internet access

Remove the Ethernet cable or USB tethering cable.

### Determine wifi interface name

As root:
```
# Note the wifi interface name, e.g. wlan0 or wlx<mac> for P/PCIe or wlp<bus>s<slot> for USB
iw dev | awk '$1=="Interface"{print $2}'   # show wireless devices
ip -br a                                   # show all devices
```

### Configure `/etc/wpa_supplicant/wpa_supplicant.conf`

Substitute <YourSSID> and <YourPassword> with relevant values.

```
wpa_passphrase "<YourSSID>" "<YourPassword>" > /etc/wpa_supplicant/wpa_supplicant.conf
```
### Backup `/etc/network/interfaces`

```
cp /etc/network/interfaces /etc/network/interfaces.backup
```

### Configure `/etc/network/interfaces`

Use a text editor like vim or nano to set up `/etc/network/interfaces`.

DHCP (Option 1): Substitute `<wlp2s0>` with your wifi interface name. **Do not give `vmbr0` an IP address**' this will be done for you later.

As root edit `/etc/network/interfaces`:
```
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
Static IP (Option 2): Substitute `<wlp2s0>` with your wifi interface name. Choose your own address, netmask, gateway. **Do not give `vmbr0` an IP address**' this will be done for you later.


```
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


### Bring up wifi interface and test connectivity: 

```
ifup <wlp2s0> # Use your wifi interface name here
ping -c 4 proxmox.com
```

## Installation Part 4. Install `udpbroadcastrelay`

### Optional install `udpbroadcastrelay` (for exporting Samba shares or browsing shares on other machines)

**Note: You still need to install `wsdd` or `wsdd2` on your virtual machine if you run Samba.**

```
apt install -y git build-essential
git clone https://github.com/gmtoomey/udpbroadcastrelay
cd udpbroadcastrelay
ls
make || gcc -O2 -o udpbroadcastrelay udpbroadcastrelay.c
install -m 755 udpbroadcastrelay /usr/local/sbin/
```


## Installation Part 5. Download and run `proxmox-wifi-bridge.sh`

The main game. Run `proxmox-wifi-bridge.sh` and install services. <vmbr0> will be given an IP address.

As root:
```
curl -O https://raw.githubusercontent.com/gmtoomey/Proxmox_With_Wifi/refs/heads/main/proxmox-wifi-bridge.sh
chmod +x ./proxmox-wifi-bridge.sh
./proxmox-wifi-bridge.sh
```

## Installation Part 6. Post installation tests

As root:
```
ip -br a # wifi device should have an IP, and vmbr0 should have the same IP with a /32 subnet mask
ip route show table 100 # Expect <IP>/<subnet> dev vmbr0 scope link linkdown 
ip rule show # Expect: 100:    from all ipproto udp sport 67 dport 68 lookup 100
systemctl status --no-pager wifi-vmbr-bridge.service dhcp-helper.service  # main services
systemctl status --no-pager wsd-relay.service llmnr-relay.service mdns-relay.service # optional Samba services
```

## Configuring  VMs

Use DHCP or set a static IP. DHCP requests will be relayed to the upstream wifi router, and for most home routers this will work.

For Samba install the usual  `wsdd` or `wsdd2` as recommended by your distribution.

# Theory of operation

First we create a wifi connection from the Proxmox server to the upstream router. '/etc/network/interfaces' without an IP for `vmbr0`. So the wifi device has its own IP and `vmr0` does not have an IP. 

Next proxmox-wifi-bridge.sh is run and creates five services:


| Service | Daemon| Operation|
| --- | --- | --- |
| wifi-vmbr-bridge.service | [parprouted](https://manpages.debian.org/trixie/parprouted/parprouted.8.en.html) | Main control script. No NAT, proxy-ARP routing between wifi and `vmbr0`. Waits until the wifi interface comes up, then sets up: packet forwarding, IP for `vmbr0`, routing rules, rules for dhcp-helper. Finally calls  parprouted for transparent IPv4 (Layer 3) proxy ARP bridging between the wifi network and `vmbr0`.  |
| dhcp-helper.service | [dhcp-helper](https://manpages.debian.org/trixie/dhcp-helper/dhcp-helper.8.en.html) |  Forwards DHCP broadcast requests between wifi device and `vmbr0` |
| wsd-relay.service | [udpbroadcastrelay](https://github.com/gmtoomey/udpbroadcastrelay)<br>multicast 239.255.255.250<br>port 3702| Relay WS-Discovery multicast between `vmbr0` and Wi-Fi |
| llmnr-relay.service | [udpbroadcastrelay](https://github.com/gmtoomey/udpbroadcastrelay)<br>multicast 224.0.0.252<br>port 5355| LLMNR relay (lets Windows resolve \\\\HOSTNAME for VMs behind the bridge) |
| mdns-relay.service | [udpbroadcastrelay](https://github.com/gmtoomey/udpbroadcastrelay)<br>multicast 224.0.0.251<br>port 5353|  mDNS relay (lets Avahi/Linux file managers see SMB hosts behind the bridge) |
