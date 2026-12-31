#!/usr/bin/env bash
# Boot the pre-installed Windows Server 2022 eval VHD under QEMU TCG, finish OOBE, provision the DC.
set -x
sudo apt-get update -qq
sudo apt-get install -y -qq qemu-system-x86 qemu-utils socat imagemagick ntfs-3g bc
mkdir -p /tmp/shots
MON=/tmp/mon
shot() { echo "screendump /tmp/shots/$1.ppm" | socat - UNIX-CONNECT:$MON >/dev/null 2>&1; sleep 2; convert /tmp/shots/$1.ppm /tmp/shots/$1.png 2>/dev/null; rm -f /tmp/shots/$1.ppm; }
key() { echo "sendkey $1" | socat - UNIX-CONNECT:$MON >/dev/null 2>&1; sleep 0.08; }
type_str() {
  local s="$1" c l
  for (( i=0; i<${#s}; i++ )); do
    c="${s:$i:1}"; l=$(echo "$c" | tr 'A-Z' 'a-z')
    case "$c" in
      ' ') key spc ;;
      '-') key minus ;;
      '.') key dot ;;
      '\') key backslash ;;
      '/') key slash ;;
      ':') key shift-semicolon ;;
      '_') key shift-minus ;;
      ',') key comma ;;
      *) if [ "$c" != "$l" ]; then key "shift-$l"; else key "$l"; fi ;;
    esac
  done
}

PW='Passw0rd2026'
curl -sSL --retry 3 -o /tmp/win.vhd "https://go.microsoft.com/fwlink/p/?linkid=2195166"
ls -l /tmp/win.vhd
qemu-img convert -O qcow2 /tmp/win.vhd /tmp/win.qcow2
rm -f /tmp/win.vhd

# put the provisioning script on C: and in the Startup folder so it runs right after OOBE
sudo modprobe nbd max_part=8
sudo qemu-nbd -c /dev/nbd0 /tmp/win.qcow2
sleep 3
sudo partprobe /dev/nbd0 || true
sleep 2
WINPART=$(lsblk -ln -o NAME,FSTYPE /dev/nbd0 | awk '$2=="ntfs" {print $1}' | head -1)
echo "winpart: $WINPART"
if [ -n "$WINPART" ]; then
  sudo mkdir -p /mnt/w
  sudo ntfs-3g /dev/$WINPART /mnt/w || sudo mount -t ntfs-3g /dev/$WINPART /mnt/w || true
  sudo cp "$GITHUB_WORKSPACE/scripts/guest-dc.ps1" /mnt/w/guest-dc.ps1
  sudo cp "$GITHUB_WORKSPACE/scripts/guest-capture.ps1" /mnt/w/guest-capture.ps1
  SU="/mnt/w/ProgramData/Microsoft/Windows/Start Menu/Programs/Startup"
  sudo mkdir -p "$SU"
  printf '@echo off\r\npowershell -ExecutionPolicy Bypass -File C:\\guest-dc.ps1 -Stage 1\r\n' | sudo tee "$SU/lab.bat" >/dev/null
  sudo ls -l "$SU" /mnt/w/guest-dc.ps1 /mnt/w/guest-capture.ps1
  sudo umount /mnt/w || true
fi
sudo qemu-nbd -d /dev/nbd0

dd if=/dev/zero of=/tmp/ans.img bs=1M count=8 status=none
mkfs.vfat /tmp/ans.img
mcopy -i /tmp/ans.img "$GITHUB_WORKSPACE/scripts/autounattend-vhd.xml" ::/autounattend.xml
qemu-system-x86_64 -accel tcg,thread=multi -m 4096 -smp 4 -cpu max \
  -drive file=/tmp/win.qcow2,format=qcow2,if=ide,cache=unsafe \
  -drive file=/tmp/ans.img,format=raw,if=floppy \
  -boot order=c -display none -vnc :0 -nic user,model=e1000 -usb -device usb-tablet \
  -monitor unix:$MON,server,nowait -daemonize -pidfile /tmp/qemu.pid
sleep 5
PID=$(cat /tmp/qemu.pid)

click() {
  local X=$(( $1 * 32767 / 1024 )) Y=$(( $2 * 32767 / 768 ))
  echo "input-send-event events=[{\"type\":\"abs\",\"data\":{\"axis\":\"x\",\"value\":$X}},{\"type\":\"abs\",\"data\":{\"axis\":\"y\",\"value\":$Y}}]" | socat - UNIX-CONNECT:$MON >/dev/null 2>&1
  sleep 0.3
  echo 'input-send-event events=[{"type":"btn","data":{"down":true,"button":"left"}}]' | socat - UNIX-CONNECT:$MON >/dev/null 2>&1
  sleep 0.2
  echo 'input-send-event events=[{"type":"btn","data":{"down":false,"button":"left"}}]' | socat - UNIX-CONNECT:$MON >/dev/null 2>&1
  sleep 0.4
}
bright() { echo "screendump /tmp/shots/probe.ppm" | socat - UNIX-CONNECT:$MON >/dev/null 2>&1; sleep 2; convert /tmp/shots/probe.ppm -colorspace Gray -format "%[fx:mean]" info: 2>/dev/null; }
# wait for Windows to show a bright page (OOBE) before typing anything
for i in $(seq 1 40); do
  sleep 30
  shot "boot_$i"
  M=$(bright)
  echo "boot t+$((i*30))s mean=$M"
  if [ -n "$M" ] && [ "$(echo "$M > 0.15" | bc -l)" = "1" ]; then echo "OOBE visible"; break; fi
done
sleep 10
shot "page_hi_there"
key ret
sleep 12
shot "page_license"
key ret
sleep 12
shot "page_after_license"
type_str "$PW"
sleep 1
key tab
type_str "$PW"
sleep 1
shot "pw_filled"
key ret
sleep 90
shot "pw_done"
key ctrl-alt-delete
sleep 10
shot "unlock_1"
type_str "$PW"
sleep 2
key ret
sleep 40
shot "desktop_1"
shot "desktop_check"
key meta_l-r
sleep 6
type_str 'powershell -ExecutionPolicy Bypass -File C:\guest-dc.ps1 -Stage 1'
sleep 2
shot "cmd_typed"
key ret
sleep 20
shot "stage1_start"
# stage 1: rename, install roles, promote the forest, then reboot (~20+ min under TCG)
for i in $(seq 1 24); do sleep 60; shot "s1_$i"; if [ $((i % 6)) -eq 0 ]; then key spc; fi; done
# after the promotion reboot: try the console unlock repeatedly in case auto logon did not fire
for i in $(seq 1 8); do
  key ctrl-alt-delete
  sleep 6
  shot "u${i}_ctrlaltdel"
  type_str "$PW"
  sleep 2
  key ret
  sleep 25
  shot "u${i}_after"
  sleep 150
done
# stage 2 creates the objects and starts the capture script; give it time
for i in $(seq 1 16); do sleep 60; shot "s2_$i"; done
# shut the guest down cleanly so the NTFS volume can be mounted
key meta_l-r
sleep 6
type_str 'shutdown /s /t 0'
sleep 2
key ret
for i in $(seq 1 20); do sleep 15; if ! kill -0 $PID 2>/dev/null; then echo "guest shut down"; break; fi; done
kill $PID 2>/dev/null || true
sleep 5
# pull the in-guest screenshots and logs off the disk
mkdir -p /tmp/guest
sudo modprobe nbd max_part=8
sudo qemu-nbd -c /dev/nbd0 /tmp/win.qcow2
sleep 5
sudo partprobe /dev/nbd0 || true
sleep 3
WINPART=$(lsblk -ln -o NAME,FSTYPE /dev/nbd0 | awk '$2=="ntfs" {print $1}' | head -1)
echo "winpart: $WINPART"
if [ -n "$WINPART" ]; then
  sudo mkdir -p /mnt/r
  sudo mount -t ntfs-3g -o ro,recover /dev/$WINPART /mnt/r || sudo mount -t ntfs-3g -o ro /dev/$WINPART /mnt/r || true
  sudo cp -v /mnt/r/guest-dc.log /tmp/guest/ 2>/dev/null || true
  sudo cp -rv /mnt/r/shots /tmp/guest/ 2>/dev/null || true
  sudo umount /mnt/r || true
fi
sudo qemu-nbd -d /dev/nbd0
ls -l /tmp/guest /tmp/guest/shots 2>/dev/null | head -40
echo "=== guest-dc.log ==="
sudo cat /tmp/guest/guest-dc.log 2>/dev/null || true
echo "=== capture.log ==="
sudo cat /tmp/guest/shots/capture.log 2>/dev/null || true
ls -l /tmp/shots | tail -5
