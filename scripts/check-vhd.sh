#!/usr/bin/env bash
# Look inside the eval VHD without booting it: is the AD DS PowerShell payload there?
set -x
sudo apt-get update -qq
sudo apt-get install -y -qq qemu-utils ntfs-3g
curl -sSL --retry 3 -o /tmp/win.vhd "https://go.microsoft.com/fwlink/p/?linkid=2195166"
ls -l /tmp/win.vhd
sudo modprobe nbd max_part=8
sudo qemu-nbd -c /dev/nbd0 -f vpc /tmp/win.vhd; sleep 6
sudo partprobe /dev/nbd0 || true; sleep 3
lsblk -ln -o NAME,FSTYPE,SIZE /dev/nbd0
P=$(lsblk -ln -o NAME,FSTYPE | awk '$2=="ntfs" {print $1}' | head -1)
echo "part: $P"
sudo mkdir -p /mnt/w
sudo mount -t ntfs-3g -o ro /dev/$P /mnt/w || sudo mount -t ntfs-3g /dev/$P /mnt/w
M="/mnt/w/Windows/System32/WindowsPowerShell/v1.0/Modules"
echo "===== modules matching AD*"
sudo ls -1 "$M" | grep -i '^AD' || echo "none"
echo "===== ADDSDeployment dir"
sudo ls -1 "$M/ADDSDeployment" 2>/dev/null || echo "ADDSDeployment MISSING"
echo "===== servermanager module"
sudo ls -1 "$M/ServerManager" 2>/dev/null | head -3 || echo "ServerManager MISSING"
echo "===== edition"
sudo cat /mnt/w/Windows/System32/config/* 2>/dev/null | head -0
sudo ls -1 /mnt/w/Windows/System32/ServerManager.exe /mnt/w/Windows/System32/dsa.msc /mnt/w/Windows/System32/dhcpmgmt.msc 2>&1
sudo ls -1 /mnt/w/Windows/System32/WindowsPowerShell/v1.0/Modules | head -40
sudo umount /mnt/w || true
sudo qemu-nbd -d /dev/nbd0
