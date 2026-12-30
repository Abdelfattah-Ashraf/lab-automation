#!/usr/bin/env bash
# Windows Server 2022 under QEMU software emulation (TCG): no hardware virtualization needed.
set -x
sudo apt-get update -qq
sudo apt-get install -y -qq qemu-system-x86 qemu-utils dosfstools mtools socat imagemagick
mkdir -p /tmp/shots
curl -sSL -o /tmp/win.iso "https://go.microsoft.com/fwlink/?linkid=2195280"
ls -l /tmp/win.iso
qemu-img create -f qcow2 /tmp/win.qcow2 40G
dd if=/dev/zero of=/tmp/ans.img bs=1M count=8 status=none
mkfs.vfat /tmp/ans.img
mcopy -i /tmp/ans.img "$GITHUB_WORKSPACE/scripts/autounattend.xml" ::/autounattend.xml
mcopy -i /tmp/ans.img "$GITHUB_WORKSPACE/scripts/postinstall.ps1" ::/postinstall.ps1 || true
qemu-system-x86_64 -accel tcg -m 4096 -smp 4 -cpu max \
  -drive file=/tmp/win.qcow2,format=qcow2,if=ide \
  -cdrom /tmp/win.iso \
  -drive file=/tmp/ans.img,format=raw,if=floppy \
  -boot order=d \
  -display none -vnc :0 \
  -monitor unix:/tmp/mon,server,nowait \
  -daemonize -pidfile /tmp/qemu.pid
sleep 10
PID=$(cat /tmp/qemu.pid)
for i in $(seq 1 16); do
  sleep 180
  echo "monitor" | socat - UNIX-CONNECT:/tmp/mon >/dev/null 2>&1 || true
  echo "screendump /tmp/shots/shot_$i.ppm" | socat - UNIX-CONNECT:/tmp/mon >/dev/null 2>&1 || true
  sleep 3
  if [ -f /tmp/shots/shot_$i.ppm ]; then
    convert /tmp/shots/shot_$i.ppm /tmp/shots/shot_$i.png || true
    rm -f /tmp/shots/shot_$i.ppm
  fi
  CPU=$(ps -o times= -p $PID 2>/dev/null | tr -d ' ')
  SZ=$(du -m /tmp/win.qcow2 | cut -f1)
  echo "t+$((i*3))min qemu_cpu_seconds=$CPU disk_mb=$SZ shots=$(ls /tmp/shots | wc -l)"
  if [ -z "$CPU" ]; then echo "qemu died"; break; fi
done
kill $PID 2>/dev/null || true
ls -l /tmp/shots
