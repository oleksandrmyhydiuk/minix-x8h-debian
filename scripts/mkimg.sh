#!/bin/bash
# Builds a bootable SD card image (neo-x8h-debian.img) inside a debian:trixie container.
# Usage:
#   1. Generate rootfs.tar on a Debian/Ubuntu host (with qemu-user-static + mmdebstrap):
#      mmdebstrap --arch=armhf --variant=minbase \
#        --include=linux-image-armmp,systemd-sysv,openssh-server,ifupdown,isc-dhcp-client,iproute2,iputils-ping,net-tools,ca-certificates,dosfstools,e2fsprogs,u-boot-tools,kmod,udev \
#        trixie rootfs.tar
#   2. Run inside docker:
#      docker run --rm --privileged -v "$PWD":/out debian:trixie /out/scripts/mkimg.sh
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq mtools dosfstools e2fsprogs fdisk u-boot-tools qemu-user-static openssl >/dev/null 2>&1

R=/r; mkdir -p $R
tar -xpf /out/rootfs.tar -C $R
KV=$(ls $R/lib/modules)

# --- system config ---
echo neo > $R/etc/hostname
printf '127.0.0.1 localhost\n127.0.1.1 neo\n' > $R/etc/hosts
cat > $R/etc/network/interfaces <<EOF
auto lo
iface lo inet loopback
auto eth0
allow-hotplug eth0
iface eth0 inet dhcp
    # Optional fallback static IP if no DHCP server is available:
    # post-up ip addr add 192.168.1.250/24 dev eth0 || true
EOF
mkdir -p $R/var/log/journal

# --- optional headless diagnostics (writes bootlog.txt to FAT BOOT partition) ---
cp /out/scripts/diagnostics/bootlog $R/usr/local/sbin/bootlog
chmod +x $R/usr/local/sbin/bootlog
cp /out/scripts/diagnostics/bootlog.service $R/etc/systemd/system/bootlog.service
mkdir -p $R/etc/systemd/system/multi-user.target.wants
ln -sf /etc/systemd/system/bootlog.service $R/etc/systemd/system/multi-user.target.wants/bootlog.service

cat > $R/etc/fstab <<EOF
LABEL=rootfs / ext4 defaults,noatime 0 1
LABEL=BOOT /boot/sd vfat defaults,nofail 0 2
EOF
mkdir -p $R/boot/sd

# Default root password: "linux" (CHANGE ON FIRST LOGIN!)
echo "root:$(openssl passwd -6 linux)" > /tmp/pw
sed -i "s|^root:[^:]*:|root:$(cut -d: -f2- /tmp/pw | sed 's/[&|]/\\&/g'):|" $R/etc/shadow
mkdir -p $R/etc/ssh/sshd_config.d
echo "PermitRootLogin yes" > $R/etc/ssh/sshd_config.d/root.conf

mount -t proc proc $R/proc || true
chroot $R apt-get update -qq >/dev/null 2>&1 || true
chroot $R apt-get update -qq >/dev/null && chroot $R apt-get install -y -qq ethtool busybox >/dev/null && chroot $R apt-get clean
umount $R/proc 2>/dev/null || true

# Generate SSH host keys
chroot $R ssh-keygen -A >/dev/null

# initramfs: SD + Ethernet drivers
cat >> $R/etc/initramfs-tools/modules <<EOF
meson_mx_sdio
dwmac_meson8b
realtek
EOF
chroot $R update-initramfs -u -k "$KV" >/dev/null

# --- boot partition contents ---
B=/b; mkdir -p $B
mkimage -A arm -O linux -T kernel -C none -a 0x00208000 -e 0x00208000 -n linux -d $R/boot/vmlinuz-$KV $B/uImage >/dev/null
mkimage -A arm -O linux -T ramdisk -C none -a 0 -e 0 -n initrd -d $R/boot/initrd.img-$KV $B/uInitrd >/dev/null
DTB_SRC=/out/dts/meson8m2-minix-neo-x8h.dtb
[ -f "$DTB_SRC" ] || DTB_SRC=/out/x8h.dtb
cp "$DTB_SRC" $B/dtb.img

cp /out/uboot/aml_autoscript.txt /tmp/boot.txt
mkimage -A arm -O linux -T script -C none -n autoscript -d /tmp/boot.txt $B/aml_autoscript >/dev/null
cp /tmp/boot.txt $B/aml_autoscript.txt

# --- assemble disk image: 1MiB gap, p1 FAT32 128MiB, p2 ext4 ---
IMG=/out/neo-x8h-debian.img
BOOT_MB=128; ROOT_MB=2048
truncate -s $((1+BOOT_MB+ROOT_MB))M $IMG
printf 'label: dos\nstart=2048, size=%d, type=c, bootable\nstart=%d, type=83\n' $((BOOT_MB*2048)) $(((1+BOOT_MB)*2048)) | sfdisk -q $IMG
rm -f /tmp/boot.fat; mkfs.vfat -F 32 -n BOOT -C /tmp/boot.fat $((BOOT_MB*1024)) >/dev/null
mcopy -i /tmp/boot.fat $B/* ::/
mkfs.ext4 -q -L rootfs -d $R /tmp/root.ext4 ${ROOT_MB}M
dd if=/tmp/boot.fat of=$IMG bs=1M seek=1 conv=notrunc status=none
dd if=/tmp/root.ext4 of=$IMG bs=1M seek=$((1+BOOT_MB)) conv=notrunc status=none
sfdisk -l $IMG
mdir -i /tmp/boot.fat ::/
echo "KERNEL=$KV"
