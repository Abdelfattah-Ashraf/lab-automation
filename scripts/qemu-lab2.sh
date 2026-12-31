#!/usr/bin/env bash
# DC and PC1 guests under QEMU TCG. OOBE is skipped with Panther\unattend.xml; the host screendumps the guest screen.
set -x
sudo apt-get update -qq
sudo apt-get install -y -qq qemu-system-x86 qemu-utils socat imagemagick ntfs-3g bc
mkdir -p /tmp/shots /tmp/guest
PW='Passw0rd2026'
MON=''
shot() { echo "screendump /tmp/shots/$1.ppm" | socat - UNIX-CONNECT:$MON >/dev/null 2>&1; sleep 2; convert /tmp/shots/$1.ppm /tmp/shots/$1.png 2>/dev/null; rm -f /tmp/shots/$1.ppm; }
key() { echo "sendkey $1" | socat - UNIX-CONNECT:$MON >/dev/null 2>&1; sleep 0.1; }
type_str() {
  local s="$1" c l
  for (( i=0; i<${#s}; i++ )); do
    c="${s:$i:1}"; l=$(echo "$c" | tr 'A-Z' 'a-z')
    case "$c" in
      ' ') key spc ;; '-') key minus ;; '.') key dot ;; '\') key backslash ;; '/') key slash ;;
      ':') key shift-semicolon ;; '_') key shift-minus ;; ',') key comma ;; '@') key shift-2 ;;
      *) if [ "$c" != "$l" ]; then key "shift-$l"; else key "$l"; fi ;;
    esac
  done
}
bright() { echo "screendump /tmp/shots/probe.ppm" | socat - UNIX-CONNECT:$MON >/dev/null 2>&1; sleep 2; convert /tmp/shots/probe.ppm -colorspace Gray -format "%[fx:mean]" info: 2>/dev/null; }

wait_desktop() { # $1 prefix  $2 tries
  for i in $(seq 1 "$2"); do
    sleep 30; shot "$1_d_$i"
    local S=$(stat -c%s "/tmp/shots/$1_d_$i.png" 2>/dev/null || echo 0)
    local M=$(bright)
    echo "$1 desktop $i size $S mean $M"
    if [ "$S" -gt 200000 ] && [ -n "$M" ] && [ "$(echo "$M > 0.22" | bc -l)" = "1" ]; then echo "$1 desktop up"; return; fi
  done
}

unlock_loop() { # $1 prefix $2 count
  for i in $(seq 1 "$2"); do
    key spc; sleep 2
    key ctrl-alt-delete; sleep 8; shot "${1}_u${i}_del"
    type_str 'Administrator'; sleep 1; key tab
    type_str "$PW"; sleep 1; key ret
    sleep 40; shot "${1}_u${i}_after"
    local S=$(stat -c%s "/tmp/shots/${1}_u${i}_after.png" 2>/dev/null || echo 0)
    local M=$(bright)
    echo "$1 unlock $i size $S mean $M"
    if [ "$S" -gt 200000 ] && [ -n "$M" ] && [ "$(echo "$M > 0.25" | bc -l)" = "1" ]; then echo "$1 logged in"; return; fi
  done
}

inject() { # $1 qcow2  $2 startup command  $3 unattend file  $4 showcase script
  sudo modprobe nbd max_part=8
  sudo qemu-nbd -c /dev/nbd0 "$1"; sleep 4
  sudo partprobe /dev/nbd0 || true; sleep 2
  local P=$(lsblk -ln -o NAME,FSTYPE /dev/nbd0 | awk '$2=="ntfs" {print $1}' | head -1)
  echo "inject part: $P"
  sudo mkdir -p /mnt/w
  sudo mount -t ntfs-3g /dev/$P /mnt/w || true
  for f in guest-dc.ps1 showcase-dc.ps1 guest-pc1.ps1 showcase-pc1.ps1; do
    sudo cp "$GITHUB_WORKSPACE/scripts/$f" /mnt/w/$f
  done
  sudo cp "$GITHUB_WORKSPACE/scripts/$3" /mnt/w/unattend.xml
  sudo mkdir -p /mnt/w/Windows/Panther
  sudo cp "$GITHUB_WORKSPACE/scripts/$3" /mnt/w/Windows/Panther/unattend.xml
  local SU="/mnt/w/ProgramData/Microsoft/Windows/Start Menu/Programs/Startup"
  sudo mkdir -p "$SU"
  printf '@echo off\r\nmove "%%~f0" "%%~f0.done"\r\n%s\r\n' "$2" | sudo tee "$SU/lab.bat" >/dev/null
  printf '@echo off\r\nif exist C:\\showcase.done goto :eof\r\npowershell -ExecutionPolicy Bypass -File C:\\%s\r\n' "$4" | sudo tee "$SU/show.bat" >/dev/null
  sudo ls -l /mnt/w/*.ps1 /mnt/w/unattend.xml /mnt/w/Windows/Panther/unattend.xml "$SU"
  sudo umount /mnt/w || true
  sudo qemu-nbd -d /dev/nbd0
}

extract() { # $1 tag
  mkdir -p /tmp/guest/$1
  sudo modprobe nbd max_part=8
  sudo qemu-nbd -c /dev/nbd0 "$1.qcow2" 2>/dev/null; sleep 6
  sudo partprobe /dev/nbd0 || true; sleep 3
  local P=$(lsblk -ln -o NAME,FSTYPE /dev/nbd0 | awk '$2=="ntfs" {print $1}' | head -1)
  echo "extract part: $P"
  sudo ntfsfix -d /dev/$P 2>&1 | tail -3 || true
  sudo mkdir -p /mnt/r
  sudo mount -t ntfs-3g -o ro /dev/$P /mnt/r || sudo mount -t ntfs-3g /dev/$P /mnt/r || true
  sudo cp -v /mnt/r/guest-dc.log /tmp/guest/$2/ 2>/dev/null || true
  sudo cp -v /mnt/r/guest-pc1.log /tmp/guest/$2/ 2>/dev/null || true
  sudo cp -v /mnt/r/showcase.log /tmp/guest/$2/ 2>/dev/null || true
  sudo cp -v /mnt/r/showcase-pc1.log /tmp/guest/$2/ 2>/dev/null || true
  sudo umount /mnt/r || true
  sudo qemu-nbd -d /dev/nbd0
  echo "--- extracted ---"; ls -l /tmp/guest/$2
}

curl -sSL --retry 3 -o /tmp/win.vhd "https://go.microsoft.com/fwlink/p/?linkid=2195166"
ls -l /tmp/win.vhd
qemu-img convert -O qcow2 /tmp/win.vhd /tmp/base.qcow2
rm -f /tmp/win.vhd
cp /tmp/base.qcow2 /tmp/dc.qcow2
cp /tmp/base.qcow2 /tmp/pc1.qcow2
rm -f /tmp/base.qcow2
inject /tmp/dc.qcow2 'powershell -ExecutionPolicy Bypass -File C:\guest-dc.ps1 -Stage 1' unattend-dc.xml showcase-dc.ps1
inject /tmp/pc1.qcow2 'powershell -ExecutionPolicy Bypass -File C:\guest-pc1.ps1 -Stage 1' unattend-pc1.xml showcase-pc1.ps1

# ---- DC ----
qemu-system-x86_64 -accel tcg,thread=multi -m 4096 -smp 4 -cpu max \
  -drive file=/tmp/dc.qcow2,format=qcow2,if=ide,cache=unsafe \
  -boot order=c -display none -vnc :0 -usb -device usb-tablet \
  -netdev socket,id=n0,listen=:1234 -device e1000,netdev=n0 \
  -monitor unix:/tmp/mon-dc,server,nowait -daemonize -pidfile /tmp/qemu-dc.pid
sleep 5
DCPID=$(cat /tmp/qemu-dc.pid)
MON=/tmp/mon-dc
wait_desktop dc 40
for i in $(seq 1 26); do sleep 60; shot "dc_s1_$i"; done
unlock_loop dc 6
for i in $(seq 1 4); do sleep 60; shot "dc_wait_$i"; done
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
wait_desktop pc1 40
for i in $(seq 1 14); do sleep 60; shot "pc1_r1_$i"; done
unlock_loop pc1 4
for i in $(seq 1 12); do sleep 60; shot "pc1_r2_$i"; done
unlock_loop pc1 3
for i in $(seq 1 8); do sleep 60; shot "pc1_r3_$i"; done
key meta_l-r; sleep 6
type_str 'powershell -ExecutionPolicy Bypass -File C:\showcase-pc1.ps1'
sleep 2; shot pc1_show_cmd; key ret
for i in $(seq 1 40); do sleep 15; shot "pc1_show_$i"; done

MON=/tmp/mon-dc
for i in $(seq 1 2); do sleep 30; shot "dc_final_$i"; done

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
extract /tmp/dc dc
extract /tmp/pc1 pc1
ls -l /tmp/shots | tail -5
