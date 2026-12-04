# Debian riscv64 + MATE 100% in RAM - Build Script

Questo repository contiene uno script per costruire un'immagine avviabile UEFI su computer x86_64 che avvii automaticamente QEMU e una piccola distribuzione Debian Trixie `riscv64` con desktop MATE.

Il guest utilizza `live-boot` con il parametro `toram`; il sistema operativo RISC-V lavora quindi dalla RAM e le modifiche sono volatili (a meno di non usare la partizione di persistenza descritta sotto).

## 📋 Requisiti di Sistema

### ⚙️ Per costruire l'immagine (sistema OSPITE)

Questi sono i requisiti minimi per eseguire `build-riscv64-ram-mate.sh`:

| Componente | Minimo | Consigliato |
|------------|--------|-------------|
| **Architettura CPU** | x86_64 (64-bit) | x86_64 con più core |
| **RAM del sistema** | 4 GB | 8 GB+ (per velocità di build) |
| **Spazio disco libero** | 20 GB | 50 GB+ (i pacchetti riscv64 sono molti) |
| **Sistema Operativo** | Linux (Debian 12+, Ubuntu, Fedora) | Qualsiasi distro con `bash`, `git`, `sudo` |
| **Supporto virtualization** | VT-x (Intel) o AMD-V (consigliato per eseguire il VM) | Non strettamente richiesto per la build |

⚠️ **IMPORTANTE:** Non è possibile costruire l'immagine su hardware degli anni 2000 (architettura i386, memoria < 1GB). È necessaria un'architettura x86_64 moderna.

### 🖥️ Per eseguire l'immagine (guest VM QEMU)

Dopo aver costruito l'immagine `debian-riscv64-ram-mate.img`, questi sono i requisiti per farla girare in QEMU:

| Componente | Minimo | Consigliato |
|------------|--------|-------------|
| **RAM allocata a QEMU** | 2 GB | 4 GB+ (default: 4096 MiB) |
| **CPU host con virtualization** | Intel VT-x o AMD-V | Versione moderna della CPU |
| **Spazio disco per l'immagine** | 6 GB | 6 GB (è fisso) |
| **GPU/Display** | Qualsiasi (usiamo driver `dummy` che funziona ovunque) | Qualsiasi video con uscita SDL |
| **Architettura CPU host** | x86_64 | x86_64 (obbligatorio per lo script) |

### 📊 Tabella riassuntiva

| Hardware | Puoi costruire l'immagine | Puoi eseguire l'immagine |
|----------|--------------------------|-------------------------|
| PC anni 2000 (i386, 512MB RAM) | ❌ No | ❌ No |
| PC anni 2000 con VT-x/AMD-V (64-bit) | ❌ No (manca architettura) | ⚠️ Forse (se 64-bit) |
| Laptop/modern computer (2010+) | ✅ Sì | ✅ Sì |
| Server/cloud moderno | ✅ Sì | ✅ Sì |

## 📦 Cosa lo script fa

Lo script `build-riscv64-ram-mate.sh` crea un'immagine `debian-riscv64-ram-mate.img` (6 GB) contenente:

1. **Partizione 1**: ESP FAT32 da 256 MiB con avvia-UEFI (`BOOTX64.EFI`)
2. **Partizione 2**: Root Linux ext4 con host Debian Trixie x86_64 minimale
3. **Partizione 3 (opzionale)**: Persistenza ext4 da ~1GB (può essere abilitata nelle opzioni di build)

L'immagine include:
- Kernel riscv64 e initramfs con `live-boot` e `toram`
- Desktop MATE completo
- Driver Xorg `dummy` (risolve problema risoluzione 640x480)
- Supporto QEMU `virt` con `-device virtio-gpu-pci`
- Rete virtuale `user` NAT
- Possibilità di persistenza delle modifiche su partizione dedicata

## 🚀 Come costruire

```bash
# 1. Clona il repository
git clone https://github.com/zdomjus60/riscv64-mate.git
cd riscv64-mate/build-riscv64-img

# 2. Rendi eseguibile lo script
chmod +x build-riscv64-ram-mate.sh

# 3. Esegui come root (richiede connessione Internet)
sudo ./build-riscv64-ram-mate.sh

# 3. Attesa: la build impiega circa 15-30 minuti
#    Viene scaricato e compilato tutto il software per riscv64

# 4. Al termine: l'immagine si trova in ../debian-riscv64-ram-mate.img
```

## ▶️ Come avviare la VM

Dopo la build, avvia la macchina virtuale:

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

## 🔑 Credenziali del guest

| Account | Password |
|---------|----------|
| `user` | `user` |
| `root` | `root` |

## 💾 Persistenza delle modifiche

La build include una terza partizione `p3` di ~1GB etichettata `PERSISTENZA`. Per usarla:

```bash
# All'interno della VM guest:
ls -la /persistenza    # Verifica montaggio
cp miofile.txt /persistenza/   # Salva file (persistono al riavitto)
sudo apt install -y nano         # Installa pacchetti (salvati)
```

Le modifiche in `/persistenza` persistono across reboots.

## 🛠️ Personalizzazione

Puoi modificare questi parametri all'inizio dello script:

- `GUEST_RAM_MB` - RAM del guest (default 4096 = 4GB)
- `IMG_SIZE_MB` - Dimensione immagine (default 6144 = 6GB)
- `LIVE_MEDIA_SIZE_MB` - Dimensione media live (default 1400)

Puoi anche commentare/rimuovere la partizione di persistenza modificando le righe delle `parted` commands nello script.

## 🐛 Problemi noti e workaround

- **Risoluzione 640x480**: Risolta usando driver Xorg `dummy` invece di `fbdev`
- **Partizione persistenza**: Se piena, le modifiche verranno perse; pulisci `/persistenza` per liberare spazio
- **Build lenta**: I pacchetti riscv64 sono molti; su hardware lento potrebbero servire 30+ minuti

## 📞 Supporto

- Segnala problemi su GitHub: https://github.com/zdomjus60/riscv64-mate/issues
- La cronologia completa di ciò che è stato analizzato e corretto è nel file `session-5843bb37-e087-4cc0-8d84-dbef7e87c398.md`

---

**Ultimo aggiornamento:** 4 dicembre 2026

*Built with ❤️ per la community RISC-V*
