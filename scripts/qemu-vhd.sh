#!/usr/bin/env bash
# Boot Microsoft's pre-installed Windows Server 2022 evaluation VHD under QEMU TCG.
set -x
sudo apt-get update -qq
sudo apt-get install -y -qq qemu-system-x86 qemu-utils socat imagemagick
mkdir -p /tmp/shots
VHD=/tmp/win.vhd
curl -sSL --retry 3 -o $VHD "https://go.microsoft.com/fwlink/p/?linkid=2195166"
ls -l $VHD
qemu-img convert -O qcow2 -p $VHD /tmp/win.qcow2
rm -f $VHD
qemu-img info /tmp/win.qcow2
qemu-system-x86_64 -accel tcg,thread=multi -m 4096 -smp 4 -cpu max \
  -drive file=/tmp/win.qcow2,format=qcow2,if=ide,cache=unsafe \
  -boot order=c \
  -display none -vnc :0 \
  -monitor unix:/tmp/mon,server,nowait \
  -nic none \
  -daemonize -pidfile /tmp/qemu.pid
sleep 5
PID=$(cat /tmp/qemu.pid)
for i in $(seq 1 40); do
  sleep 60
  echo "screendump /tmp/shots/shot_$i.ppm" | socat - UNIX-CONNECT:/tmp/mon >/dev/null 2>&1 || true
  sleep 3
  if [ -f /tmp/shots/shot_$i.ppm ]; then
    convert /tmp/shots/shot_$i.ppm /tmp/shots/shot_$i.png || true
    rm -f /tmp/shots/shot_$i.ppm
  fi
  CPU=$(ps -o times= -p $PID 2>/dev/null | tr -d ' ')
  SZ=$(du -m /tmp/win.qcow2 | cut -f1)
  echo "t+$((i*2))min qemu_cpu_seconds=$CPU disk_mb=$SZ shots=$(ls /tmp/shots | wc -l)"
  if [ -z "$CPU" ]; then echo "qemu died"; break; fi
  if [ $i -ge 10 ] && [ $((i % 2)) -eq 0 ]; then echo "sendkey ret" | socat - UNIX-CONNECT:/tmp/mon >/dev/null 2>&1 || true; fi
  if [ $i -eq 12 ]; then echo "sendkey ctrl-alt-delete" | socat - UNIX-CONNECT:/tmp/mon >/dev/null 2>&1 || true; fi
done
kill $PID 2>/dev/null || true
ls -l /tmp/shots
