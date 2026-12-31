#!/usr/bin/env bash
# Boot two Windows Server 2022 guests under QEMU TCG: DC (domain controller) and PC1 (client).
set -x
sudo apt-get update -qq
sudo apt-get install -y -qq qemu-system-x86 qemu-utils socat imagemagick ntfs-3g bc
mkdir -p /tmp/shots /tmp/guest
PW='Passw0rd2026'
MON=''
shot() {
  echo "screendump /tmp/shots/$1.ppm" | socat - UNIX-CONNECT:$MON >/dev/null 2>&1; sleep 2
  convert /tmp/shots/$1.ppm /tmp/shots/$1.png 2>/dev/null; rm -f /tmp/shots/$1.ppm
  local S=$(stat -c%s "/tmp/shots/$1.png" 2>/dev/null || echo 0)
  if [ "$S" -lt 12000 ]; then
    echo "sendkey spc" | socat - UNIX-CONNECT:$MON >/dev/null 2>&1; sleep 4
    echo "screendump /tmp/shots/$1.ppm" | socat - UNIX-CONNECT:$MON >/dev/null 2>&1; sleep 2
    convert /tmp/shots/$1.ppm /tmp/shots/$1.png 2>/dev/null; rm -f /tmp/shots/$1.ppm
  fi
}
key() { echo "sendkey $1" | socat - UNIX-CONNECT:$MON >/dev/null 2>&1; sleep 0.08; }
type_str() {
  local s="$1" c l
  for (( i=0; i<${#s}; i++ )); do
    c="${s:$i:1}"; l=$(echo "$c" | tr 'A-Z' 'a-z')
    case "$c" in
      ' ') key spc ;; '-') key minus ;; '.') key dot ;; '\') key backslash ;; '/') key slash ;;
      ':') key shift-semicolon ;; '_') key shift-minus ;; ',') key comma ;;
      *) if [ "$c" != "$l" ]; then key "shift-$l"; else key "$l"; fi ;;
    esac
  done
}
bright() { echo "screendump /tmp/shots/probe.ppm" | socat - UNIX-CONNECT:$MON >/dev/null 2>&1; sleep 2; convert /tmp/shots/probe.ppm -colorspace Gray -format "%[fx:mean]" info: 2>/dev/null; }

wait_oobe() { # $1 prefix
  for i in $(seq 1 50); do
    sleep 30
    shot "$1_boot_$i"
    M=$(bright); echo "$1 boot t+$((i*30))s mean=$M"
    if [ -n "$M" ] && [ "$(echo "$M > 0.15" | bc -l)" = "1" ]; then echo "$1 OOBE visible"; return; fi
  done
}

oobe_and_login() { # $1 prefix
  sleep 10; shot "$1_page_hi_there"
  key ret; sleep 12; shot "$1_page_license"
  key ret; sleep 12; shot "$1_page_after_license"
  type_str "$PW"; sleep 1; key tab; type_str "$PW"; sleep 1; shot "$1_pw_filled"
  key ret; sleep 90; shot "$1_pw_done"
  key ctrl-alt-delete; sleep 10; shot "$1_unlock_1"
  type_str "$PW"; sleep 2; key ret; sleep 45; shot "$1_desktop"
  key meta_l-r; sleep 6
  type_str "$2"; sleep 2; shot "$1_cmd_typed"; key ret
}

unlock_loop() { # $1 prefix $2 count $3 gap
  for i in $(seq 1 "$2"); do
    key spc; sleep 3
    key ctrl-alt-delete; sleep 8; shot "${1}_u${i}_del"
    type_str "$PW"; sleep 2; key ret; sleep 40; shot "${1}_u${i}_after"
    local S=$(stat -c%s "/tmp/shots/${1}_u${i}_after.png" 2>/dev/null || echo 0)
    local M=$(bright)
    echo "$1 unlock $i size $S mean $M"
    if [ -n "$M" ] && [ "$(echo "$M > 0.35" | bc -l)" = "1" ] && [ "$S" -gt 150000 ]; then echo "$1 logged in"; return; fi
    sleep "$3"
  done
}

mount_ro() { # $1 qcow2  -> sets WINPART
  sudo modprobe nbd max_part=8
  sudo qemu-nbd -c /dev/nbd0 "$1"; sleep 6
  sudo partprobe /dev/nbd0 || true; sleep 3
  WINPART=$(lsblk -ln -o NAME,FSTYPE /dev/nbd0 | awk '$2=="ntfs" {print $1}' | head -1)
  echo "winpart: $WINPART"
}

extract() { # $1 tag
  mkdir -p /tmp/guest/$1
  sudo mkdir -p /mnt/r
  sudo mount -t ntfs-3g -o ro,recover /dev/$WINPART /mnt/r || sudo mount -t ntfs-3g -o ro /dev/$WINPART /mnt/r || true
  sudo cp -v /mnt/r/guest-dc.log /tmp/guest/$1/ 2>/dev/null || true
  sudo cp -v /mnt/r/guest-pc1.log /tmp/guest/$1/ 2>/dev/null || true
  sudo cp -v /mnt/r/showcase.log /tmp/guest/$1/ 2>/dev/null || true
  sudo cp -v /mnt/r/showcase-pc1.log /tmp/guest/$1/ 2>/dev/null || true
  sudo cp -rv /mnt/r/shots /tmp/guest/$1/ 2>/dev/null || true
  sudo umount /mnt/r || true
  sudo qemu-nbd -d /dev/nbd0
}

inject() { # $1 qcow2 $2 startup bat line
  sudo modprobe nbd max_part=8
  sudo qemu-nbd -c /dev/nbd0 "$1"; sleep 4
  sudo partprobe /dev/nbd0 || true; sleep 2
  local P=$(lsblk -ln -o NAME,FSTYPE /dev/nbd0 | awk '$2=="ntfs" {print $1}' | head -1)
  echo "inject part: $P"
  sudo mkdir -p /mnt/w
  sudo mount -t ntfs-3g /dev/$P /mnt/w || true
  for f in guest-dc.ps1 guest-capture.ps1 guest-pc1.ps1 guest-pc1-capture.ps1; do
    sudo cp "$GITHUB_WORKSPACE/scripts/$f" /mnt/w/$f
  done
  local SU="/mnt/w/ProgramData/Microsoft/Windows/Start Menu/Programs/Startup"
  sudo mkdir -p "$SU"
  printf '@echo off\r\nmove "%%~f0" "%%~f0.done"\r\n%s\r\n' "$2" | sudo tee "$SU/lab.bat" >/dev/null
  sudo ls -l /mnt/w/*.ps1 "$SU"
  sudo umount /mnt/w || true
  sudo qemu-nbd -d /dev/nbd0
}

curl -sSL --retry 3 -o /tmp/win.vhd "https://go.microsoft.com/fwlink/p/?linkid=2195166"
ls -l /tmp/win.vhd
qemu-img convert -O qcow2 /tmp/win.vhd /tmp/base.qcow2
rm -f /tmp/win.vhd
cp /tmp/base.qcow2 /tmp/dc.qcow2
cp /tmp/base.qcow2 /tmp/pc1.qcow2
rm -f /tmp/base.qcow2

inject /tmp/dc.qcow2 'powershell -ExecutionPolicy Bypass -File C:\guest-dc.ps1 -Stage 1'
inject /tmp/pc1.qcow2 'powershell -ExecutionPolicy Bypass -File C:\guest-pc1.ps1 -Stage 1'

dd if=/dev/zero of=/tmp/ans.img bs=1M count=8 status=none
mkfs.vfat /tmp/ans.img
mcopy -i /tmp/ans.img "$GITHUB_WORKSPACE/scripts/autounattend-vhd.xml" ::/autounattend.xml

# ---- DC ----
qemu-system-x86_64 -accel tcg,thread=multi -m 4096 -smp 4 -cpu max \
  -drive file=/tmp/dc.qcow2,format=qcow2,if=ide,cache=unsafe \
  -drive file=/tmp/ans.img,format=raw,if=floppy \
  -boot order=c -display none -vnc :0 -usb -device usb-tablet \
  -netdev socket,id=n0,listen=:1234 -device e1000,netdev=n0 \
  -monitor unix:/tmp/mon-dc,server,nowait -daemonize -pidfile /tmp/qemu-dc.pid
sleep 5
DCPID=$(cat /tmp/qemu-dc.pid)
MON=/tmp/mon-dc
wait_oobe dc
oobe_and_login dc 'powershell -ExecutionPolicy Bypass -File C:\guest-dc.ps1 -Stage 1'
sleep 20; shot dc_stage1_start
for i in $(seq 1 26); do sleep 60; shot "dc_s1_$i"; if [ $((i % 6)) -eq 0 ]; then key spc; fi; done
unlock_loop dc 3 90
for i in $(seq 1 6); do sleep 60; shot "dc_wait_$i"; done
# walk the consoles in the guest; the host takes the screenshots
key meta_l-r; sleep 6
type_str 'powershell -ExecutionPolicy Bypass -File C:\showcase-dc.ps1'
sleep 2; shot dc_show_cmd; key ret
for i in $(seq 1 80); do sleep 15; shot "dc_show_$i"; done

# ---- PC1 ----
qemu-system-x86_64 -accel tcg,thread=multi -m 3072 -smp 2 -cpu max \
  -drive file=/tmp/pc1.qcow2,format=qcow2,if=ide,cache=unsafe \
  -boot order=c -display none -vnc :1 -usb -device usb-tablet \
  -netdev socket,id=n0,connect=127.0.0.1:1234 -device e1000,netdev=n0 \
  -monitor unix:/tmp/mon-pc1,server,nowait -daemonize -pidfile /tmp/qemu-pc1.pid
sleep 5
PCPID=$(cat /tmp/qemu-pc1.pid)
MON=/tmp/mon-pc1
wait_oobe pc1
oobe_and_login pc1 'powershell -ExecutionPolicy Bypass -File C:\guest-pc1.ps1 -Stage 1'
for i in $(seq 1 8); do sleep 60; shot "pc1_r1_$i"; done
unlock_loop pc1 4 90
for i in $(seq 1 12); do sleep 60; shot "pc1_r2_$i"; done
key meta_l-r; sleep 6
type_str 'powershell -ExecutionPolicy Bypass -File C:\showcase-pc1.ps1'
sleep 2; shot pc1_show_cmd; key ret
for i in $(seq 1 40); do sleep 15; shot "pc1_show_$i"; done

# back to the DC for the last state
MON=/tmp/mon-dc
for i in $(seq 1 3); do sleep 60; shot "dc_final_$i"; done

# shut both guests down cleanly
for M in /tmp/mon-pc1 /tmp/mon-dc; do
  MON=$M
  key meta_l-r; sleep 6; type_str 'shutdown /s /t 0'; sleep 2; key ret; sleep 5
done
for i in $(seq 1 30); do
  sleep 15
  if ! kill -0 $PCPID 2>/dev/null && ! kill -0 $DCPID 2>/dev/null; then echo "guests down"; break; fi
done
kill $PCPID $DCPID 2>/dev/null || true
sleep 5

mount_ro /tmp/dc.qcow2; extract dc
mount_ro /tmp/pc1.qcow2; extract pc1
ls -lR /tmp/guest | head -60
echo "=== dc log ==="; sudo cat /tmp/guest/dc/guest-dc.log 2>/dev/null || true
echo "=== dc capture log ==="; sudo cat /tmp/guest/dc/shots/capture.log 2>/dev/null || true
echo "=== pc1 log ==="; sudo cat /tmp/guest/pc1/guest-pc1.log 2>/dev/null || true
echo "=== showcase dc ==="; sudo cat /tmp/guest/dc/showcase.log 2>/dev/null || true
echo "=== showcase pc1 ==="; sudo cat /tmp/guest/pc1/showcase-pc1.log 2>/dev/null || true
