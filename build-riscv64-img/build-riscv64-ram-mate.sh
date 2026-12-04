#!/usr/bin/env bash
set -Eeuo pipefail

# ==============================================================================
# Debian Trixie riscv64 + MATE, avviato da QEMU e residente in RAM.
#
# L'immagine prodotta e' un disco x86_64 UEFI contenente:
#   - un host Debian minimale che avvia automaticamente QEMU;
#   - kernel, initramfs e supporto live del guest riscv64.
#
# Il guest usa live-boot con "toram": il sistema viene letto dalla RAM e le
# modifiche vengono perse allo spegnimento.
# ==============================================================================

WORK_DIR="${WORK_DIR:-/var/tmp/rv-ram-mate-v5}"
OUT_IMG="${OUT_IMG:-$PWD/debian-riscv64-ram-mate.img}"
DEBIAN_SUITE="${DEBIAN_SUITE:-trixie}"
DEBIAN_MIRROR="${DEBIAN_MIRROR:-http://deb.debian.org/debian}"
GUEST_RAM_MB="${GUEST_RAM_MB:-4096}"
GUEST_SMP="${GUEST_SMP:-4}"
IMG_SIZE_MB="${IMG_SIZE_MB:-6144}"
LIVE_MEDIA_SIZE_MB="${LIVE_MEDIA_SIZE_MB:-1400}"
HOST_LABEL="RISCV_HOST"

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Esegui questo script come root (es. sudo $0)." >&2
  exit 1
fi
if [[ "$(uname -m)" != "x86_64" ]]; then
  echo "Questa build richiede un host x86_64." >&2
  exit 1
fi
if [[ -z "$WORK_DIR" || "$WORK_DIR" == "/" ]]; then
  echo "WORK_DIR non valida: $WORK_DIR" >&2
  exit 1
fi
if (( IMG_SIZE_MB < 4096 )); then
  echo "IMG_SIZE_MB deve essere almeno 4096." >&2
  exit 1
fi

HOST_ROOT="$WORK_DIR/host-root"
GUEST_ROOT="$WORK_DIR/guest-root"
STAGE="$WORK_DIR/stage"
MNT_HOST="$WORK_DIR/mnt-host"
MNT_EFI="$WORK_DIR/mnt-efi"
MNT_LIVE="$WORK_DIR/mnt-live"
LOOP_DEV=""
LIVE_LOOP=""

mount_chroot_vfs() {
  local target="$1"
  mkdir -p "$target"/{dev,dev/pts,proc,sys,run}
  mountpoint -q "$target/dev" || mount --bind /dev "$target/dev"
  mountpoint -q "$target/dev/pts" || mount --bind /dev/pts "$target/dev/pts"
  mountpoint -q "$target/proc" || mount -t proc proc "$target/proc"
  mountpoint -q "$target/sys" || mount -t sysfs sys "$target/sys"
  mountpoint -q "$target/run" || mount -t tmpfs tmpfs "$target/run"
}

umount_chroot_vfs() {
  local target="$1"
  local m
  for m in run dev/pts dev proc sys; do
    mountpoint -q "$target/$m" && umount -l "$target/$m" || true
  done
}

cleanup() {
  set +e
  umount_chroot_vfs "$GUEST_ROOT"
  umount_chroot_vfs "$HOST_ROOT"
  for m in "$MNT_LIVE" "$MNT_EFI" "$MNT_HOST"; do
    mountpoint -q "$m" && umount -l "$m"
  done
  if [[ -n "$LIVE_LOOP" ]]; then
    losetup -d "$LIVE_LOOP" 2>/dev/null
  fi
  if [[ -n "$LOOP_DEV" ]]; then
    losetup -d "$LOOP_DEV" 2>/dev/null
  fi
}
trap cleanup EXIT
trap 'echo "Build interrotta alla riga $LINENO." >&2' ERR

echo "[1/7] Installazione degli strumenti di build..."
export DEBIAN_FRONTEND=noninteractive
export LC_ALL=C
apt-get update -qq
apt-get install -y -qq \
  debootstrap qemu-user-static binfmt-support \
  grub-efi-amd64-bin parted dosfstools e2fsprogs \
  squashfs-tools zstd ca-certificates

# Una build nuova evita di riutilizzare rootfs lasciati a meta' da errori precedenti.
cleanup
rm -rf -- "$WORK_DIR"
mkdir -p "$HOST_ROOT" "$GUEST_ROOT" "$STAGE" "$MNT_HOST" "$MNT_EFI" "$MNT_LIVE"

systemctl start binfmt-support 2>/dev/null || true
modprobe binfmt_misc 2>/dev/null || true
if [[ ! -e /proc/sys/fs/binfmt_misc/qemu-riscv64 ]]; then
  echo "Registrazione binfmt qemu-riscv64 non disponibile." >&2
  exit 1
fi

echo "[2/7] Creazione del rootfs Debian ${DEBIAN_SUITE} riscv64..."
debootstrap --arch=riscv64 --foreign --variant=minbase \
  "$DEBIAN_SUITE" "$GUEST_ROOT" "$DEBIAN_MIRROR"
cp /usr/bin/qemu-riscv64-static "$GUEST_ROOT/usr/bin/"
mount_chroot_vfs "$GUEST_ROOT"
chroot "$GUEST_ROOT" /debootstrap/debootstrap --second-stage

cat > "$GUEST_ROOT/etc/apt/sources.list" <<EOF
deb ${DEBIAN_MIRROR} ${DEBIAN_SUITE} main contrib non-free non-free-firmware
EOF

cat > "$GUEST_ROOT/setup-guest.sh" <<'EOF'
#!/bin/bash
set -Eeuo pipefail
export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export LC_ALL=C

apt-get update -qq
apt-get install -y -qq \
  linux-image-riscv64 live-boot initramfs-tools \
  locales keyboard-configuration console-setup \
  sudo network-manager dbus-x11 lightdm \
  mate-desktop-environment-core mate-terminal \
  xserver-xorg-core xserver-xorg-video-dummy xserver-xorg-input-libinput

sed -i 's/^# *it_IT.UTF-8 UTF-8/it_IT.UTF-8 UTF-8/' /etc/locale.gen
locale-gen
update-locale LANG=it_IT.UTF-8
echo "riscv-mate" > /etc/hostname
cat > /etc/hosts <<HOSTS
127.0.0.1 localhost
127.0.1.1 riscv-mate
HOSTS

cat > /etc/default/keyboard <<KBD
XKBMODEL="pc105"
XKBLAYOUT="it"
XKBVARIANT=""
XKBOPTIONS=""
KBD

if ! id -u user >/dev/null 2>&1; then
  useradd -m -s /bin/bash -G sudo,video,audio,plugdev,netdev user
fi
echo "user:user" | chpasswd
echo "root:root" | chpasswd

mkdir -p /etc/lightdm/lightdm.conf.d
cat > /etc/lightdm/lightdm.conf.d/99-autologin.conf <<LDM
[Seat:*]
autologin-user=user
autologin-user-timeout=0
user-session=mate
LDM

# Virtio e overlay devono essere presenti nell'initramfs del guest.
cat > /etc/initramfs-tools/modules <<MODULES
virtio_pci
virtio_blk
virtio_net
virtio_gpu
overlay
squashfs
MODULES
update-initramfs -u -k all

# Persistence partition auto-mount
echo '/dev/vda3 /persistenza ext4 defaults 0 0' >> /etc/fstab

apt-get clean
rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*
EOF
chmod +x "$GUEST_ROOT/setup-guest.sh"
chroot "$GUEST_ROOT" /setup-guest.sh
rm -f "$GUEST_ROOT/setup-guest.sh" "$GUEST_ROOT/usr/bin/qemu-riscv64-static"
umount_chroot_vfs "$GUEST_ROOT"

GUEST_KERNEL=$(find "$GUEST_ROOT/boot" -maxdepth 1 -type f -name 'vmlinux-*' -printf '%f\n' | sort -V | tail -n 1)
GUEST_KVER="${GUEST_KERNEL#vmlinux-}"
if [[ -z "$GUEST_KERNEL" || ! -f "$GUEST_ROOT/boot/initrd.img-$GUEST_KVER" ]]; then
  echo "Kernel o initramfs riscv64 non trovato." >&2
  exit 1
fi
cp "$GUEST_ROOT/boot/$GUEST_KERNEL" "$STAGE/vmlinux-riscv64"
cp "$GUEST_ROOT/boot/initrd.img-$GUEST_KVER" "$STAGE/initrd-riscv64.img"

echo "[3/7] Creazione del supporto live riscv64..."
mksquashfs "$GUEST_ROOT" "$STAGE/filesystem.squashfs" \
  -comp zstd -Xcompression-level 15 -noappend -no-xattrs \
  -wildcards -e 'dev/*' 'proc/*' 'sys/*' 'run/*' 'tmp/*'

truncate -s "${LIVE_MEDIA_SIZE_MB}M" "$STAGE/live-media.img"
mkfs.ext4 -F -L RISCV_LIVE "$STAGE/live-media.img" >/dev/null
LIVE_LOOP=$(losetup --find --show "$STAGE/live-media.img")
mount "$LIVE_LOOP" "$MNT_LIVE"
mkdir -p "$MNT_LIVE/live"
cp "$STAGE/filesystem.squashfs" "$MNT_LIVE/live/filesystem.squashfs"
umount "$MNT_LIVE"
losetup -d "$LIVE_LOOP"
LIVE_LOOP=""

echo "[4/7] Creazione dell'host x86_64 minimale..."
debootstrap --arch=amd64 --variant=minbase \
  "$DEBIAN_SUITE" "$HOST_ROOT" "$DEBIAN_MIRROR"
cat > "$HOST_ROOT/etc/apt/sources.list" <<EOF
deb ${DEBIAN_MIRROR} ${DEBIAN_SUITE} main contrib non-free non-free-firmware
EOF
mount_chroot_vfs "$HOST_ROOT"
chroot "$HOST_ROOT" apt-get update -qq
chroot "$HOST_ROOT" apt-get install -y -qq \
  linux-image-amd64 qemu-system-misc qemu-system-gui \
  xserver-xorg-core xserver-xorg-video-dummy xserver-xorg-input-libinput \
  xinit xauth xfonts-base

echo "qemu-riscv-host" > "$HOST_ROOT/etc/hostname"
cat > "$HOST_ROOT/etc/fstab" <<EOF
LABEL=$HOST_LABEL / ext4 defaults 0 1
EOF
mkdir -p "$HOST_ROOT/opt/riscv"
cp "$STAGE/vmlinux-riscv64" "$STAGE/initrd-riscv64.img" "$STAGE/live-media.img" \
  "$HOST_ROOT/opt/riscv/"

cat > "$HOST_ROOT/usr/local/bin/start-riscv-mate" <<EOF
#!/bin/sh
set -eu
exec /usr/bin/qemu-system-riscv64 \\
  -name debian-riscv64-mate \\
  -machine virt \\
  -cpu rv64 \\
  -m ${GUEST_RAM_MB}M \\
  -smp ${GUEST_SMP} \\
  -kernel /opt/riscv/vmlinux-riscv64 \\
  -initrd /opt/riscv/initrd-riscv64.img \\
  -append 'boot=live toram live-media=/dev/vda live-media-path=/live console=ttyS0' \\
  -drive file=/opt/riscv/live-media.img,format=raw,if=none,readonly=on,id=live \\
  -device virtio-blk-pci,drive=live \\
  -device virtio-gpu-pci \\
  -device virtio-keyboard-pci \\
  -device virtio-tablet-pci \\
  -netdev user,id=net0 \\
  -device virtio-net-pci,netdev=net0 \\
  -display sdl,gl=off \\
  -full-screen \\
  -serial null
EOF
chmod +x "$HOST_ROOT/usr/local/bin/start-riscv-mate"

mkdir -p "$HOST_ROOT/etc/X11"
cat > "$HOST_ROOT/etc/X11/xorg-qemu.conf" <<'EOF'
Section "ServerLayout"
    Identifier "QemuLayout"
    Screen "QemuScreen" 0 0
EndSection
Section "Device"
    Identifier "Card0"
    Driver "dummy"
EndSection
Section "Screen"
    Identifier "QemuScreen"
    Device "Card0"
    DefaultDepth 24
EndSection
EOF

cat > "$HOST_ROOT/etc/systemd/system/riscv-mate.service" <<'EOF'
[Unit]
Description=QEMU Debian riscv64 MATE
After=systemd-udev-settle.service
Conflicts=getty@tty1.service

[Service]
Type=simple
TTYPath=/dev/tty1
StandardInput=tty
StandardOutput=journal
StandardError=journal
ExecStart=/usr/bin/xinit /usr/local/bin/start-riscv-mate -- /usr/lib/xorg/Xorg :0 vt1 -nolisten tcp -config /etc/X11/xorg-qemu.conf
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
chroot "$HOST_ROOT" systemctl enable riscv-mate.service
chroot "$HOST_ROOT" apt-get clean
rm -rf "$HOST_ROOT/var/lib/apt/lists"/* "$HOST_ROOT/tmp"/* "$HOST_ROOT/var/tmp"/*
umount_chroot_vfs "$HOST_ROOT"

HOST_KERNEL=$(find "$HOST_ROOT/boot" -maxdepth 1 -type f -name 'vmlinuz-*' -printf '%f\n' | sort -V | tail -n 1)
HOST_KVER="${HOST_KERNEL#vmlinuz-}"
if [[ -z "$HOST_KERNEL" || ! -f "$HOST_ROOT/boot/initrd.img-$HOST_KVER" ]]; then
  echo "Kernel o initramfs dell'host non trovato." >&2
  exit 1
fi
mkdir -p "$STAGE/grub"
cp "$HOST_ROOT/boot/$HOST_KERNEL" "$STAGE/grub/vmlinuz-host"
cp "$HOST_ROOT/boot/initrd.img-$HOST_KVER" "$STAGE/grub/initrd-host.img"

echo "[5/7] Preparazione di GRUB UEFI..."
cat > "$STAGE/grub/grub.cfg" <<EOF
set default=0
set timeout=2
set gfxmode=1024x768
set gfxpayload=keep
terminal_output gfxterm

menuentry 'Debian riscv64 MATE in RAM' {
    search --no-floppy --set=root --label $HOST_LABEL
    linux /boot/vmlinuz-host root=LABEL=$HOST_LABEL rw quiet persist
    initrd /boot/initrd-host.img
}
EOF

echo "[6/7] Creazione dell'immagine GPT/UEFI: $OUT_IMG"
truncate -s "${IMG_SIZE_MB}M" "$OUT_IMG"
parted -s "$OUT_IMG" mklabel gpt
parted -s "$OUT_IMG" mkpart ESP fat32 1MiB 257MiB
parted -s "$OUT_IMG" set 1 esp on

# Root partition - reduced to 90% leaving room for persistence
parted -s "$OUT_IMG" mkpart LINUX ext4 257MiB 90%

# Persistence partition - remaining ~10% (~1GB on 6GB image)
parted -s "$OUT_IMG" mkpart PERSISTENZA ext4 90% 100%
parted -s "$OUT_IMG" set 3 legacy_on

LOOP_DEV=$(losetup --find --partscan --show "$OUT_IMG")
partprobe "$LOOP_DEV" 2>/dev/null || true
udevadm settle 2>/dev/null || true
for _ in {1..20}; do
  [[ -b "${LOOP_DEV}p1" && -b "${LOOP_DEV}p2" ]] && break
  sleep 0.25
done
[[ -b "${LOOP_DEV}p1" && -b "${LOOP_DEV}p2" ]] || {
  echo "Partizioni loop non disponibili su $LOOP_DEV." >&2
  exit 1
}
mkfs.vfat -F 32 -n EFI "${LOOP_DEV}p1" >/dev/null
mkfs.ext4 -F -L "$HOST_LABEL" "${LOOP_DEV}p2" >/dev/null

mount "${LOOP_DEV}p2" "$MNT_HOST"
mkdir -p "$MNT_HOST/boot/efi" "$MNT_HOST/persistenza"
mount "${LOOP_DEV}p1" "$MNT_EFI"
mount "${LOOP_DEV}p3" "$MNT_HOST/persistenza"

# cp -a conserva proprietari, permessi, collegamenti e file di dispositivo.
cp -a "$HOST_ROOT"/. "$MNT_HOST"/
mkdir -p "$MNT_HOST/boot" "$MNT_EFI/EFI/BOOT"
cp "$STAGE/grub/vmlinuz-host" "$STAGE/grub/initrd-host.img" "$MNT_HOST/boot/"

grub-mkstandalone \
  --format=x86_64-efi \
  --modules="part_gpt ext2 fat search search_label linux normal configfile gfxterm" \
  --output="$MNT_EFI/EFI/BOOT/BOOTX64.EFI" \
  --locales="" --fonts="" \
  "boot/grub/grub.cfg=$STAGE/grub/grub.cfg"

sync

echo "[7/7] Verifica e finalizzazione..."
test -s "$MNT_EFI/EFI/BOOT/BOOTX64.EFI"
test -s "$MNT_HOST/boot/vmlinuz-host"
test -s "$MNT_HOST/opt/riscv/live-media.img"
test -s "$MNT_HOST/opt/riscv/initrd-riscv64.img"
umount "$MNT_EFI"
umount "$MNT_HOST"
losetup -d "$LOOP_DEV"
LOOP_DEV=""
cleanup

cat <<EOF

Fatto! Immagine creata: $OUT_IMG

Credenziali del guest:
  utente: user
  password: user
  root: root

Il guest funziona interamente dalla RAM; le modifiche vengono perse allo
spegnimento. Assicurati che il computer abbia memoria sufficiente per QEMU
(${GUEST_RAM_MB} MiB) oltre a quella necessaria all'host.
EOF
