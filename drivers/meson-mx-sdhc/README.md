# Out-of-tree `meson-mx-sdhc` Driver

Debian's `armmp` kernel (`6.12.x`) does not enable `CONFIG_MMC_MESON_MX_SDHC`.  
This directory contains the mainline `meson-mx-sdhc` driver source from Linux `v6.12.117` (`drivers/mmc/host/`), which is required to access the internal eMMC (`mmcblk1`) on the Minix Neo X8-H (Amlogic S812 / `meson8m2`).

## Build & Install (on the device)

```bash
apt-get install -y linux-headers-$(uname -r) build-essential
make -C /lib/modules/$(uname -r)/build M=$(pwd) modules
mkdir -p /lib/modules/$(uname -r)/updates
cp meson-mx-sdhc.ko /lib/modules/$(uname -r)/updates/
depmod -a
update-initramfs -u -k $(uname -r)
```

If booting from eMMC, update the raw boot partition afterwards:

```bash
/usr/local/sbin/emmc-write-boot $(uname -r)
```

> **License:** `GPL-2.0+` (Copyright (C) 2020 Martin Blumenstingl).
