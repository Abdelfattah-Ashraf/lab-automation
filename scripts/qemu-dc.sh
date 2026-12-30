#!/usr/bin/env bash
# Boot the pre-installed Windows Server 2022 evaluation VHD under QEMU TCG, log in, and provision the DC.
set -x
sudo apt-get update -qq
sudo apt-get install -y -qq qemu-system-x86 qemu-utils socat imagemagick dosfstools mtools ntfs-3g chntpw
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

curl -sSL --retry 3 -o /tmp/win.vhd "https://go.microsoft.com/fwlink/p/?linkid=2195166"
ls -l /tmp/win.vhd
qemu-img convert -O qcow2 /tmp/win.vhd /tmp/win.qcow2
rm -f /tmp/win.vhd

# clear the Administrator password offline so the guest logs in with an empty password
sudo modprobe nbd max_part=8
sudo qemu-nbd -c /dev/nbd0 /tmp/win.qcow2
sleep 3
sudo partprobe /dev/nbd0 || true
sleep 2
PARTS=$(lsblk -ln -o NAME,SIZE /dev/nbd0 | awk 'NR>1 {print $1" "$2}')
echo "parts: $PARTS"
WINPART=$(lsblk -ln -o NAME,FSTYPE /dev/nbd0 | awk '$2=="ntfs" {print $1}' | head -1)
echo "winpart: $WINPART"
sudo mkdir -p /mnt/w
if [ -n "$WINPART" ]; then
  sudo ntfs-3g -o remove_hiberfile /dev/$WINPART /mnt/w || sudo mount -t ntfs-3g /dev/$WINPART /mnt/w || true
  ls /mnt/w | head
  echo 'y' | sudo chntpw -u Administrator /mnt/w/Windows/System32/config/SAM > /tmp/chntpw.log 2>&1 || true
  tail -5 /tmp/chntpw.log
  sudo umount /mnt/w || true
fi
sudo qemu-nbd -d /dev/nbd0

# script disk for the guest
dd if=/dev/zero of=/tmp/scripts.img bs=1M count=16 status=none
mkfs.vfat /tmp/scripts.img
mcopy -i /tmp/scripts.img "$GITHUB_WORKSPACE/scripts/guest-dc.ps1" ::/guest-dc.ps1

qemu-system-x86_64 -accel tcg,thread=multi -m 4096 -smp 4 -cpu max \
  -drive file=/tmp/win.qcow2,format=qcow2,if=ide,cache=unsafe \
  -drive file=/tmp/scripts.img,format=raw,if=ide \
  -boot order=c -display none -vnc :0 -nic user,model=e1000 \
  -monitor unix:$MON,server,nowait -daemonize -pidfile /tmp/qemu.pid
sleep 5
PID=$(cat /tmp/qemu.pid)

for i in $(seq 1 14); do
  sleep 60
  shot "boot_$i"
  echo "boot t+${i}min cpu=$(ps -o times= -p $PID | tr -d ' ') disk=$(du -m /tmp/win.qcow2 | cut -f1)"
  if [ $((i % 3)) -eq 0 ]; then key ret; fi
done

# log in with the cleared password, then run stage 1 from the second disk
key ctrl-alt-delete; sleep 5
shot "login_1"
key ret; sleep 45
shot "after_login"
key meta_l-r; sleep 3
type_str 'powershell -ExecutionPolicy Bypass -File D:\guest-dc.ps1 -Stage 1'
sleep 1
key ret
sleep 30
shot "stage1_start"
for i in $(seq 1 12); do sleep 60; shot "stage1_$i"; done
for i in $(seq 1 12); do sleep 60; shot "stage2_$i"; done
kill $PID 2>/dev/null || true
ls -l /tmp/shots | tail -5
