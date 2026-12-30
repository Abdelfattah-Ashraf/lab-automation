#!/usr/bin/env bash
# Boot the pre-installed Windows Server 2022 eval VHD under QEMU TCG, finish OOBE, provision the DC.
set -x
sudo apt-get update -qq
sudo apt-get install -y -qq qemu-system-x86 qemu-utils socat imagemagick ntfs-3g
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
  SU="/mnt/w/ProgramData/Microsoft/Windows/Start Menu/Programs/Startup"
  sudo mkdir -p "$SU"
  printf '@echo off\r\npowershell -ExecutionPolicy Bypass -File C:\\guest-dc.ps1 -Stage 1\r\n' | sudo tee "$SU/lab.bat" >/dev/null
  sudo ls -l "$SU" /mnt/w/guest-dc.ps1
  sudo umount /mnt/w || true
fi
sudo qemu-nbd -d /dev/nbd0

qemu-system-x86_64 -accel tcg,thread=multi -m 4096 -smp 4 -cpu max \
  -drive file=/tmp/win.qcow2,format=qcow2,if=ide,cache=unsafe \
  -boot order=c -display none -vnc :0 -nic user,model=e1000 \
  -monitor unix:$MON,server,nowait -daemonize -pidfile /tmp/qemu.pid
sleep 5
PID=$(cat /tmp/qemu.pid)

for i in $(seq 1 5); do sleep 60; shot "boot_$i"; done
# OOBE page 1: administrator password (typed twice), then Finish
key tab
type_str "$PW"
key tab
type_str "$PW"
sleep 1
key tab
key ret
sleep 40
shot "oobe_pw_done"
# walk the remaining OOBE pages (region, keyboard, license) with Next/Enter
for i in $(seq 1 12); do
  shot "oobe_$i"
  key ret
  sleep 25
done
shot "desktop_check"
# run the provisioning script explicitly
key meta_l-r
sleep 4
type_str 'powershell -ExecutionPolicy Bypass -File C:\guest-dc.ps1 -Stage 1'
sleep 1
key ret
sleep 30
shot "stage1_start"
for i in $(seq 1 22); do sleep 60; shot "s1_$i"; done
for i in $(seq 1 25); do sleep 60; shot "s2_$i"; done
kill $PID 2>/dev/null || true
ls -l /tmp/shots | tail -5
