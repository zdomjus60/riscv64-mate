# Debian riscv64 + MATE 100% in RAM - Build Script

This repository contains a script to build a UEFI-bootable image on an x86_64 computer that automatically starts QEMU and a small Debian Trixie `riscv64` distribution with MATE desktop.

The guest uses `live-boot` with the `toram` parameter; the RISC-V operating system therefore works from RAM and changes are volatile (unless using the persistence partition described below).

## 📋 System Requirements

### ⚙️ To build the image (HOST system)

These are the minimum requirements to run `build-riscv64-ram-mate.sh`:

| Component | Minimum | Recommended |
|-----------|---------|-------------|
| **CPU Architecture** | x86_64 (64-bit) | x86_64 with more cores |
| **Host RAM** | 4 GB | 8 GB+ (for faster build) |
| **Free disk space** | 20 GB | 50 GB+ (riscv64 packages are numerous) |
| **Operating System** | Linux (Debian 12+, Ubuntu, Fedora) | Any distro with `bash`, `git`, `sudo` |
| **Virtualization support** | VT-x (Intel) or AMD-V (recommended to run the VM) | Not strictly required for the build |

⚠️ **IMPORTANT:** It is not possible to build the image on hardware from the 2000s (i386 architecture, < 1GB memory). An x86_64 modern architecture is required.

### 🖥️ To run the image (guest VM QEMU)

After building the `debian-riscv64-ram-mate.img` image, these are the requirements to run it in QEMU:

| Component | Minimum | Recommended |
|-----------|---------|-------------|
| **RAM allocated to QEMU** | 2 GB | 4 GB+ (default: 4096 MiB) |
| **Host CPU with virtualization** | Intel VT-x or AMD-V | Modern CPU version |
| **Disk space for the image** | 6 GB | 6 GB (fixed) |
| **GPU/Display** | Any (we use the `dummy` driver which works everywhere) | Any video with SDL output |
| **Host CPU architecture** | x86_64 | x86_64 (required for the script) |

### 📊 Summary Table

| Hardware | Can you build the image | Can you run the image |
|----------|------------------------|----------------------|
| PC from year 2000 (i386, 512MB RAM) | ❌ No | ❌ No |
| PC from year 2000 with VT-x/AMD-V (64-bit) | ❌ No (missing architecture) | ⚠️ Maybe (if 64-bit) |
| Laptop/modern computer (2010+) | ✅ Yes | ✅ Yes |
| Modern server/cloud | ✅ Yes | ✅ Yes |

## 📦 What the script does

The script `build-riscv64-ram-mate.sh` creates a `debian-riscv64-ram-mate.img` image (6 GB) containing:

1. **Partition 1**: ESP FAT32, 256 MiB, with UEFI boot (`BOOTX64.EFI`)
2. **Partition 2**: Root Linux ext4 with minimal Debian Trixie x86_64 host
3. **Partition 3 (optional)**: Persistence ext4, ~1 GB (can be enabled in build options)

The image includes:
- RISC-V kernel and initramfs with `live-boot` and `toram`
- Complete MATE desktop
- Xorg `dummy` driver (fixes 640x480 resolution problem)
- QEMU `virt` support with `-device virtio-gpu-pci`
- NAT virtual network `user`
- Possibility to persist changes on dedicated partition

## 🚀 How to build

```bash
# 1. Clone the repository
git clone https://github.com/zdomjus60/riscv64-mate.git
cd riscv64-mate/build-riscv64-img

# 2. Make the script executable
chmod +x build-riscv64-ram-mate.sh

# 3. Run as root (requires Internet connection)
sudo ./build-riscv64-ram-mate.sh

# 3. Wait: the build takes approximately 15-30 minutes
#    All software for riscv64 is downloaded and compiled

# 4. When complete: the image is in ../debian-riscv64-ram-mate.img
```

## ▶️ How to start the VM

After building, start the virtual machine:

```bash
qemu-system-riscv64 \
  -name debian-riscv64-mate \
  -machine virt \
  -cpu rv64 \
  -m 4096M \
  -smp 4 \
  -kernel /opt/riscv/vmlinux-riscv64 \
  -initrd /opt/riscv/initrd-riscv64.img \
  -drive file=/opt/riscv/live-media.img,format=raw,if=none,readonly=on,id=live \
  -device virtio-blk-pci,drive=live \
  -device virtio-gpu-pci \
  -device virtio-keyboard-pci \
  -device virtio-tablet-pci \
  -netdev user,id=net0 \
  -device virtio-net-pci,netdev=net0 \
  -display sdl,gl=off \
  -full-screen \
  -serial null
```

## 🔑 Guest credentials

| Account | Password |
|---------|----------|
| `user` | `user` |
| `root` | `root` |

## 💾 Persistence of changes

The build includes a third `p3` partition, ~1 GB labeled `PERSISTENCE`. To use it:

```bash
# Inside the guest VM:
ls -la /persistencia    # Check mount
cp myfile.txt /persistencia/   # Save file (persists across reboots)
sudo apt install -y nano         # Install packages (saved)
```

Changes in `/persistencia` persist across reboots.

## 🛠️ Customization

You can modify these parameters at the beginning of the script:

- `GUEST_RAM_MB` - Guest RAM (default 4096 = 4GB)
- `IMG_SIZE_MB` - Image size (default 6144 = 6GB)
- `LIVE_MEDIA_SIZE_MB` - Live media size (default 1400)

You can also comment out/remove the persistence partition by modifying the `parted` commands in the script.

## 🐛 Known issues and workarounds

- **640x480 resolution**: Fixed by using Xorg `dummy` driver instead of `fbdev`
- **Persistence partition**: If full, changes will be lost; clean `/persistenza` to free space
- **Slow build**: Many riscv64 packages; on slow hardware may take 30+ minutes

## 📞 Support

- Report issues on GitHub: https://github.com/zdomjus60/riscv64-mate/issues
- Full history of what was analyzed and fixed is in the file `session-5843bb37-e087-4cc0-8d84-dbef7e87c398.md`

---

**Last updated:** 4 December 2026

*Built with ❤️ for the RISC-V community*
