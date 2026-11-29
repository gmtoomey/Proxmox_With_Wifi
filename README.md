# Proxmox_With_Wifi
##Overview Create a Proxmox server with Wifi

In this guide we add wifi to to a Proxmox server. This guide uses regular linux routing rather than NAT. DHCP and SAMBA are supported. NFS works with no changes.


SAMBA is supported. This allows a VM to install Samba and shares are visible to windows machines. This does not replace WSDD or WSDD2; they needed like any regular Samba installation.


# Glossary

| Term | Meaning |
| --- | --- |
| NAT | Network Address Translation. Not used here. |
| SAMBA | Allows Linux to share files with Windows computers using the Server Message Block (SMB) protocol   |
| parprouted deamon |  transparent IPv4 (Layer 3) proxy ARP bridging across network interfaces  |
| dhcp-helper deamon | relays VM DHCP requests to the upstream router |
| udpbroadcastrelay deamon |  listens for UDP broadcast or multicast packets on a specified port and retransmits them across other network interfaces. Used to relays WS-Discovery so Windows can see Samba shares |
| Wifi router | upstream Wifi router from your Proxmox machine  |
| Wifi device | wifi device connected to Proxmox machine  |
| VM | Proxmox virtual machine  |





# Presequisites

The basic requirements are a an x86 computer, Proxmox 9.3 or above, and a wifi adaptor, and a wifi router. 

##Recommended Wifi Devices

Proxmox VE 9.3 uses a  7.X Linux kernel with in-tree Linux kernel drivers for modern wifi6 and wifi7 devices. An-tree Linux kernel driver and pre-installed firmware supports the following chipsets:


### Supported chipset families with Proxmox 9.3

Most modern PCIe, M.2, and USB wireless adapters are directly supported. Proxmox9.2 firmware for these devices is included in [pve-firmware](https://pve.proxmox.com/wiki/Firmware_Updates).

Intel (iwlwifi driver). Most Intel PCIe and M.2 cards work natively, including the AX200 , AX20, AX210, AX211, BE200, BE202, and older AC 7260/8260/9260 series.

MediaTek (mt76 / mt7921e / mt7921u / mt7925 driver). Wi-Fi 6, 6E, and 7 chipsets—such as the MT7921, MT7922, MT7925, and USB MT7612U—have mainline support and firmware included in the default pve-firmware bundle.
 
Qualcomm Atheros (ath9k / ath10k / ath11k / ath12k driver). Older 802.11n (ath9k, which requires no external firmware) and newer Wi-Fi 5/6/7 chipsets (QCA6174, QCA988x, WCN6855, WCN7850) work without extra driver compilation.

Realtek (rtw88 / rtw89 / rtl8xxxu driver )Chipsets like RTL8821CE, RTL8822CE, RTL8852AE/BE/CE, and RTL8922AE.



# Features
#









# Installation

## Install Proxmox 
9.3 and later

##  Get temporary internet access

## Install WPA Supplicant

We need to get wpasupplicant is not included in the standard Proxmox installation.

we Will install WPA supplicant using a temporary Ethernet vsblror USB tethering from your phone. Boot these methods give your tem[prary access voa DHCP.

The first method is easiest. Just connect an Ethernet cable from your router to your Proxmox machine. Your should obtain a et

Connect Proxmox using temporary Ethernet or USB tethering from your phone.

```
apt update
apt install -y wpasupplicant wireless-tools iw parprouted dhcp-helper vim
```

## Remove temporary internet access

## Determine wifi interface name

## Get wifi working

## Determine wifi interface name


In a root shell:
```
ip link        # note the interface name, e.g. wlan0 or wlx<mac>

```

```
cp /etc/network/interfaces /etc/network/interfaces.backup. 
```
### Configure /etc/network/interfaces

Use a text editor to set up /etc/network/interfaces. Do not give vmbr0 an IP address.

Alternative 2: wifi gets its IP using using DHCP:

```
auto lo
iface lo inet loopback

iface nic0 inet manual

auto  [wifi_interface]
iface [wlp2s0] inet dhcp
    wpa-conf /etc/wpa_supplicant/wpa_supplicant.conf

auto vmbr0
iface vmbr0 inet static
        bridge-ports none
        bridge-stp off
        bridge-fd 0
        hwaddress 02:00:00:63:00:01

```
Alternative 2: wifi gets a static IP

```
auto lo
iface lo inet loopback

iface nic0 inet manual

auto  [wifi_interface]
iface [wlp2s0] inet dhcp


iface [wlp2s0] inet static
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


###Test connectivity: 




```
ping -c 4 proxmox.com
```

## Optional install udpbroadcastrelay (for Samba)


```
sudo apt install -y git build-essential
git clone https://github.com/gmtoomey/udpbroadcastrelay
cd udpbroadcastrelay
ls
make || gcc -O2 -o udpbroadcastrelay udpbroadcastrelay.c
sudo install -m 755 udpbroadcastrelay /usr/local/sbin/
```

# Install WIFI_Ethernet Bridge.sh service

```
curl -O https://raw.githubusercontent.com/gmtoomey/Proxmox_With_Wifi/refs/heads/main/proxmox-wifi-bridge.sh
chmod +x ./proxmox-wifi-bridge.sh
./proxmox-wifi-bridge.sh
```

# Post installation tests

# Theory of operation

Five services are created by wifi-eth-bridge.sh 


| Service | Daemon| Operation|
| --- | --- | --- |
| wifi-eth-bridge.service | [parprouted](https://manpages.debian.org/trixie/parprouted/parprouted.8.en.html) | Main control script. No NAT, proxy-ARP routing between wifi and vmbr0. Waits until the wifi interface comes up, then sets up: packet forwarding, IP for vmbr0, routing rules, rules for dhcp-helper. Finally calls  parprouted for transparent IPv4 (Layer 3) proxy ARP bridging between the wifi network and vmbr0.  |
| dhcp-helper.service | [dhcp-helper](https://manpages.debian.org/trixie/dhcp-helper/dhcp-helper.8.en.html)] |  Forwards DHCP broadcast requests between  wifi and vmbr0 |
| wsd-relay.service | [udpbroadcastrelay](https://github.com/gmtoomey/udpbroadcastrelay) | Relay WS-Discovery multicast between vmbr0 and Wi-Fi |
| llmnr-relay.service | [udpbroadcastrelay](https://github.com/gmtoomey/udpbroadcastrelay)   | LLMNR relay (lets Windows resolve \\\\HOSTNAME for VMs behind the bridge) |
| mdns-relay.service | [udpbroadcastrelay](https://github.com/gmtoomey/udpbroadcastrelay)  |  mDNS relay (lets Avahi/Linux file managers see SMB hosts behind the bridge) |



