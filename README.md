# Minix Neo X8-H (Amlogic S812): Headless Debian on eMMC

[Українська версія (Ukrainian)](README.uk.md)

Running mainline **Debian 13 (Trixie)** with Debian `armmp` kernel **`6.12.117+deb13-armmp`** on a **Minix Neo X8-H** (`Amlogic S812` / `meson8m2`), booting directly from internal **eMMC** without an SD card and accessible via **SSH over Ethernet**.

> Pre-built compressed SD card image and kernel/eMMC boot files are available in **[GitHub Releases](../../releases)**.

---

## Hardware & What Works

- **SoC:** Amlogic S812 (`meson8m2`, quad-core Cortex-A9 `armv7l`)
- **Ethernet:** SMSC LAN8720 PHY in RMII mode (with its own 50 MHz crystal) — **working**
- **Internal eMMC:** 14.6 GiB (`mmcblk1`) at 25 MHz, 8-bit bus via out-of-tree `meson-mx-sdhc` — **working**
- **SD Card:** `mmcblk0` — **working** (also serves as emergency recovery boot)
- **SPI NOR Flash:** 2 MiB (`mtd0`) holding stock U-Boot + env — **readable** (write-protected / read-only from Linux)
- **GPU (`lima`):** **disabled** in DTB (causes `imprecise external abort` on `lima_pmu_suspend`)

## Repository Structure

| Path | Description |
|---|---|
| `dts/meson8m2-minix-neo-x8h.dts`, `.dtb` | Working Device Tree for Minix Neo X8-H (and `meson8m2-mxiii-plus.dts` base reference) |
| `drivers/meson-mx-sdhc/` | Out-of-tree eMMC controller driver source from Linux `v6.12.117` (not enabled in Debian `armmp`) |
| `uboot/` | U-Boot `aml_autoscript.txt` (SD boot) and `aml-emmc.txt` (SD + raw eMMC boot) |
| `initramfs/` | `initramfs-tools` hook & `local-top/looproot` script to mount ext4 rootfs from raw eMMC offset |
| `scripts/mkimg.sh` | Builds the bootable SD card image (`neo-x8h-debian.img`) in Docker |
| `scripts/setup-emmc.sh` | Configures `initramfs` (`looproot`) and installs `/usr/local/sbin/emmc-write-boot` |
| `scripts/emmc-write-boot` | Writes `uImage`, `dtb.img`, and `uInitrd` to raw offsets in the eMMC `data` area |
| `scripts/diagnostics/` | Optional `bootlog` systemd service that dumps `ip a`, `ethtool`, `dmesg`, and journal to the FAT `BOOT` partition for headless debugging without UART |

---

## Quick Start (SD Card Boot)

1. Download `neo-x8h-debian.img.xz` from [Releases](../../releases) (or build it yourself with `scripts/mkimg.sh`).
2. Decompress and flash to an SD card:
   ```bash
   xz -d neo-x8h-debian.img.xz
   sudo dd if=neo-x8h-debian.img of=/dev/sdX bs=4M status=progress conv=fsync
   ```
3. Insert the SD card into the Minix Neo X8-H (with **no USB cable** connected to a PC, otherwise it enters Amlogic USB Burning mode `1b8e:c003`).
4. Hold the **Reset** button (toothpick method) while powering on the box until U-Boot runs `aml_autoscript` and saves `bootcmd`.
5. Find the box IP from your router's DHCP leases and connect via SSH:
   - **Username:** `root`
   - **Password:** `linux` (**change immediately!**)
   - *Note:* If using the pre-built release image, regenerate SSH host keys on first boot: `rm -f /etc/ssh/ssh_host_* && dpkg-reconfigure openssh-server`.

---

## Boot Chain & eMMC Layout

U-Boot and its environment live on the **2 MiB SPI NOR flash** (env at `0x100000`, size `0x10000`). Because Linux cannot write to the SPI flash on this board, U-Boot `bootcmd` is updated via `aml_autoscript` on an SD card + toothpick reset:

```text
SPI NOR: u-boot + env
  bootcmd = run start_linux; run start_emmc; run storeboot
    start_linux : SD (FAT): uImage, uInitrd, dtb.img            -> root=LABEL=rootfs
    start_emmc  : eMMC raw: 1800M uImage, 1808M dtb, 1816M uInitrd
                  root=/dev/loop0 looproot=emmc:1954545664      -> ext4 "emmcroot" @1864M
```

Sector 0 of the eMMC holds the Amlogic **MPT** partition table (not MBR). Do **not** overwrite sector 0 with an MBR/GPT table. Instead, the kernel, DTB, initrd, and ext4 `emmcroot` filesystem are placed inside the Android `data` region starting at `1800 MiB`:

- `1800 MiB`: `uImage` (max 8 MiB)
- `1808 MiB`: `dtb.img` (max 8 MiB)
- `1816 MiB`: `uInitrd` (max 48 MiB)
- `1864 MiB` (`1954545664` bytes): `ext4` root filesystem (`emmcroot`), mounted via `initramfs` `looproot`

---

## Key DTB Fixes (vs `meson8m2-mxiii-plus.dts`)

1. **`ethernet@c9410000`:** `compatible = "amlogic,meson6-dwmac"` (avoids enabling the SoC clock output that collides with the LAN8720's own 50 MHz crystal), `reg = <... 0xc1108108 0x4>`, only `stmmaceth` clock, `phy-mode = "rmii"`, no `reset-gpios` on PHY, 4-bit pinmux (`eth_txd0/1`, `eth_rxd0/1`).
2. **`power-controller` (`pwrc`):** removed `vpu` clock/assigned-clocks so `meson_ee_pwrc` probes cleanly (required for Ethernet memory power domain).
3. **`gpu@c0000`:** `status = "disabled"` (prevents `lima_pmu_suspend` crash).
4. **`mmc@8e00` (SDHC):** moved to port C (`sdxc-c-emmc`), `bus-width = <8>`, `max-frequency = <25000000>`, `no-sdio`, `no-sd`, no `mmc-pwrseq` (50 MHz / high-speed caused `CMD25` write errors).
5. **`spi@8c80`:** enabled with `jedec,spi-nor` (`flash@0`) and `nor` pinctrl.

---

## Maintenance & Kernel Updates

> [!WARNING]
> **Upgrading the Debian kernel package will break eMMC boot** until the out-of-tree `meson-mx-sdhc` module is rebuilt for the new kernel version!

Either hold the kernel package:

```bash
apt-mark hold linux-image-armmp
```

Or after installing a new kernel:

1. Rebuild `meson-mx-sdhc.ko` against `/lib/modules/<new-ver>/build` and place it in `/lib/modules/<new-ver>/updates/` + `depmod -a`.
2. Run `update-initramfs -u -k <new-ver>`.
3. Flash kernel, DTB, and initrd to eMMC: `/usr/local/sbin/emmc-write-boot <new-ver>`.
4. **Recovery:** insert an SD card with `neo-x8h-debian.img` — SD boot always takes priority over eMMC.
