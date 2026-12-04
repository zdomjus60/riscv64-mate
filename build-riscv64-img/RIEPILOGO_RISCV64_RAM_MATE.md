# Debian riscv64 + MATE in RAM — Project Summary

**Last update:** 4 December 2026

## Goal

Create a UEFI-bootable image on an x86_64 computer that automatically starts QEMU and a small Debian Trixie `riscv64` distribution with MATE desktop.

The guest uses `live-boot` with the `toram` parameter; the RISC-V operating system therefore works from RAM and changes are volatile.

## Main Files

- Build script: `/home/debian/Documenti/build-riscv64-ram-mate.sh`
- Generated image: `/home/debian/Documenti/debian-riscv64-ram-mate.img`
- Build temporary directory: `/var/tmp/rv-ram-mate-v5`

The script has been verified with `bash -n` and is executable. The complete build was successfully executed by the user.

## Image Architecture

The default image occupies 6 GiB and contains two partitions:

1. ESP FAT32, 256 MiB, with `/EFI/BOOT/BOOTX64.EFI` (Standalone GRUB x86_64).
2. ext4 partition `RISCV_HOST` with a minimal Debian Trixie x86_64 host.

The host contains in `/opt/riscv`:

- `vmlinux-riscv64`: guest kernel;
- `initrd-riscv64.img`: initramfs generated with `initramfs-tools` and `live-boot`;
- `live-media.img`: ext4 disk containing `/live/filesystem.squashfs`.

The systemd service `riscv-mate.service` automatically starts Xorg and QEMU on `tty1`. QEMU uses `virt` machine, `rv64` CPU, 4096 MiB RAM and 4 default vCPUs. The live disk is connected as VirtIO in read-only mode and is identified in the guest as `/dev/vda`.

## Main guest parameters:

```text
boot=live toram live-media=/dev/vda live-media-path=/live console=ttyS0
```

## Guest credentials

- User: `user`
- User password: `user`
- Root password: `root`

LightDM is configured for automatic user `user` login in the MATE session.

## Regenerating the image

```bash
cd /home/debian/Documenti
sudo ./build-riscv64-ram-mate.sh
```

Warning: the script recreates the work directory and overwrites the destination image. Requires root, network access, and significant temporary space.

## Configurable environment variables

- `WORK_DIR`
- `OUT_IMG`
- `DEBIAN_SUITE` (default `trixie`)
- `DEBIAN_MIRROR`
- `GUEST_RAM_MB` (default `4096`)
- `GUEST_SMP` (default `4`)
- `IMG_SIZE_MB` (default `6144`)
- `LIVE_MEDIA_SIZE_MB` (default `1400`)

## Performed installation to disk

Target disk confirmed: `/dev/sda` (238.5 GiB). The command used to copy the entire image:

```bash
sudo dd if="$HOME/Documenti/debian-riscv64-ram-mate.img" \
  of=/dev/sda bs=16M status=progress conv=fsync
sync
```

Warning: `dd` on `/dev/sda` deletes all partitions and data on the disk.

## Additional data partition

After copying, the GPT backup was moved to the end of the disk and free space was assigned to a new partition `/dev/sda3`:

```bash
sudo sgdisk -e /dev/sda
sudo parted -s /dev/sda mkpart RISCV_DATA ext4 6GiB 100%
sudo mkfs.ext4 -L RISCV_DATA /dev/sda3
```

Final state detected with `lsblk`:

- `/dev/sda1`: 256 MiB, EFI;
- `/dev/sda2`: 5.7 GiB, host `RISCV_HOST`;
- `/dev/sda3`: 232.5 GiB, data partition `RISCV_DATA`.

## Proof status

The build and disk preparation are completed. UEFI boot and actual QEMU/MATE startup have not yet been verified by the user.

At first boot, select the support via UEFI. The GRUB entry is `Debian riscv64 MATE in RAM`. Loading the system into RAM may take time. The computer must have sufficient memory both for the host and for the 4096 MiB assigned to the guest.

## Notes for future interventions

- Do not re-introduce the artisan initrd x86_64: it lacked shell, BusyBox applets, `unsquashfs`, libraries and necessary data.
- Do not re-introduce the `chown` shim: it altered owners in the rootfs and is not necessary with the current build.
- The `debconf` messages during `debootstrap --second-stage`, the D-Bus warnings in chroot and the APT warning about `_apt` were not fatal errors in the old build.
- If you increase the guest content a lot, increase `LIVE_MEDIA_SIZE_MB` and, if necessary, `IMG_SIZE_MB`.
- If you change the default image size beyond 6 GiB, also update the starting point used to manually create the subsequent data partition.
- The `RISCV_DATA` partition is not automatically mounted by the guest; it is currently just available data space on the physical medium.

---
**Last update:** 4 December 2026

*Built with ❤️ for the RISC-V community*
