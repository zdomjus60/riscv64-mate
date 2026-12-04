# Debian riscv64 + MATE in RAM — riepilogo del progetto

Data ultimo aggiornamento: 4 dicembre 2026

## Obiettivo

Creare un'immagine avviabile UEFI su computer x86_64 che avvii automaticamente QEMU e una piccola distribuzione Debian Trixie `riscv64` con desktop MATE. Il guest utilizza `live-boot` con il parametro `toram`; il sistema operativo RISC-V lavora quindi dalla RAM e le modifiche sono volatili.

## File principali

- Build script: `/home/debian/Documenti/build-riscv64-ram-mate.sh`
- Immagine generata: `/home/debian/Documenti/debian-riscv64-ram-mate.img`
- Directory temporanea di build: `/var/tmp/rv-ram-mate-v5`

Lo script e' stato verificato con `bash -n` ed e' eseguibile. La build completa e' stata eseguita con successo dall'utente.

## Architettura dell'immagine

L'immagine predefinita occupa 6 GiB e contiene due partizioni:

1. ESP FAT32 da 256 MiB con `/EFI/BOOT/BOOTX64.EFI` (GRUB standalone x86_64).
2. Partizione ext4 `RISCV_HOST` con un host Debian Trixie x86_64 minimale.

L'host contiene in `/opt/riscv`:

- `vmlinux-riscv64`: kernel del guest;
- `initrd-riscv64.img`: initramfs generato con `initramfs-tools` e `live-boot`;
- `live-media.img`: disco ext4 contenente `/live/filesystem.squashfs`.

Il servizio systemd `riscv-mate.service` avvia Xorg e QEMU automaticamente su `tty1`. QEMU usa macchina `virt`, CPU `rv64`, 4096 MiB RAM e 4 vCPU predefiniti. Il disco live e' collegato come VirtIO in sola lettura e viene identificato nel guest come `/dev/vda`.

Parametri principali del guest:

```text
boot=live toram live-media=/dev/vda live-media-path=/live console=ttyS0
```

## Credenziali del guest

- Utente: `user`
- Password utente: `user`
- Password root: `root`

LightDM e' configurato per l'autologin dell'utente `user` nella sessione MATE.

## Rigenerare l'immagine

```bash
cd /home/debian/Documenti
sudo ./build-riscv64-ram-mate.sh
```

Attenzione: lo script ricrea la directory di lavoro e sovrascrive l'immagine di destinazione. Richiede root, accesso di rete e parecchio spazio temporaneo.

Variabili configurabili tramite ambiente:

- `WORK_DIR`
- `OUT_IMG`
- `DEBIAN_SUITE` (predefinito `trixie`)
- `DEBIAN_MIRROR`
- `GUEST_RAM_MB` (predefinito `4096`)
- `GUEST_SMP` (predefinito `4`)
- `IMG_SIZE_MB` (predefinito `6144`)
- `LIVE_MEDIA_SIZE_MB` (predefinito `1400`)

## Installazione effettuata su disco

Disco di destinazione confermato: `/dev/sda` (238,5 GiB). Il comando usato per copiare l'intera immagine:

```bash
sudo dd if="$HOME/Documenti/debian-riscv64-ram-mate.img" \
  of=/dev/sda bs=16M status=progress conv=fsync
sync
```

Attenzione: `dd` su `/dev/sda` cancella tutte le partizioni e i dati del disco.

## Partizione dati aggiuntiva

Dopo la copia, la GPT di backup e' stata spostata alla fine del disco e lo spazio libero e' stato assegnato a una nuova partizione `/dev/sda3`:

```bash
sudo sgdisk -e /dev/sda
sudo parted -s /dev/sda mkpart RISCV_DATA ext4 6GiB 100%
sudo mkfs.ext4 -L RISCV_DATA /dev/sda3
```

Stato finale rilevato con `lsblk`:

- `/dev/sda1`: 256 MiB, EFI;
- `/dev/sda2`: 5,7 GiB, host `RISCV_HOST`;
- `/dev/sda3`: 232,5 GiB, partizione dati `RISCV_DATA`.

## Stato della prova

La build e la preparazione del disco sono completate. L'avvio UEFI e l'effettivo avvio di QEMU/MATE devono ancora essere verificati dall'utente.

Al primo boot selezionare il supporto tramite UEFI. La voce GRUB e' `Debian riscv64 MATE in RAM`. La copia del sistema in RAM puo' richiedere tempo. Il computer deve avere memoria sufficiente sia per l'host sia per i 4096 MiB assegnati al guest.

## Note per eventuali interventi futuri

- Non reintrodurre il vecchio initrd x86_64 artigianale: mancava di shell, applet BusyBox, `unsquashfs`, librerie e dati necessari.
- Non reintrodurre lo shim di `chown`: alterava i proprietari nel rootfs e non e' necessario con la build attuale.
- I messaggi `debconf` durante `debootstrap --second-stage`, gli avvisi D-Bus in chroot e l'avviso APT su `_apt` non erano errori fatali nella vecchia build.
- Se si aumenta molto il contenuto del guest, aumentare `LIVE_MEDIA_SIZE_MB` e, se necessario, `IMG_SIZE_MB`.
- Se si cambia la dimensione predefinita dell'immagine oltre 6 GiB, aggiornare anche il punto d'inizio usato per creare manualmente la partizione dati successiva.
- La partizione `RISCV_DATA` non e' automaticamente montata dal guest; attualmente e' solo spazio dati disponibile sul supporto fisico.
