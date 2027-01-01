#!/usr/bin/env bash
set -x
sudo apt-get update -qq
sudo apt-get install -y -qq qemu-utils ntfs-3g
curl -sSL --retry 3 -o /tmp/win.vhd "https://go.microsoft.com/fwlink/p/?linkid=2195166"
sudo modprobe nbd max_part=8
sudo qemu-nbd -c /dev/nbd0 -f vpc /tmp/win.vhd; sleep 6
sudo partprobe /dev/nbd0 || true; sleep 3
P=$(lsblk -ln -o NAME,FSTYPE | awk '$2=="ntfs" {print $1}' | head -1)
sudo mkdir -p /mnt/w
sudo mount -t ntfs-3g -o ro /dev/$P /mnt/w || sudo mount -t ntfs-3g /dev/$P /mnt/w
echo "===== AD DS payload in WinSxS"
sudo ls -1 /mnt/w/Windows/WinSxS 2>/dev/null | grep -iE "directoryservices|ad-domain|addsdeploy" | head -20 || echo "no AD DS payload"
echo "===== dcpromo / adprep / ntdsapi"
sudo ls -1 /mnt/w/Windows/System32/ntdsapi.dll /mnt/w/Windows/System32/dcpromo.exe /mnt/w/Windows/System32/adprep 2>&1 | head
echo "===== AD schema / ntds"
sudo ls -1 /mnt/w/Windows/System32/ntds* 2>&1 | head
echo "===== ServerManager feature list"
sudo ls -1 /mnt/w/Windows/System32/ServerManager 2>&1 | head
sudo umount /mnt/w || true
sudo qemu-nbd -d /dev/nbd0
