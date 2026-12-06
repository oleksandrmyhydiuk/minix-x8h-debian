#!/bin/sh
set -e
K=$(uname -r)
# --- initramfs: loop root from raw eMMC offset ---
cat > /etc/initramfs-tools/scripts/local-top/looproot <<'EOF'
#!/bin/sh
PREREQ=""
prereqs() { echo "$PREREQ"; }
case "$1" in prereqs) prereqs; exit 0;; esac
LR=""
for x in $(cat /proc/cmdline); do case "$x" in looproot=*) LR="${x#looproot=}";; esac; done
[ -z "$LR" ] && exit 0
DEV="${LR%%:*}"; OFF="${LR#*:}"
modprobe meson_mx_sdhc 2>/dev/null || true
modprobe loop || true
i=0; while [ ! -b "/dev/$DEV" ] && [ $i -lt 30 ]; do sleep 1; i=$((i+1)); done
/sbin/losetup -o "$OFF" /dev/loop0 "/dev/$DEV"
EOF
chmod +x /etc/initramfs-tools/scripts/local-top/looproot
cat > /etc/initramfs-tools/hooks/looproot <<'EOF'
#!/bin/sh
case "$1" in prereqs) exit 0;; esac
. /usr/share/initramfs-tools/hook-functions
copy_exec /usr/sbin/losetup /sbin
manual_add_modules loop meson_mx_sdhc
EOF
chmod +x /etc/initramfs-tools/hooks/looproot
grep -qx meson_mx_sdhc /etc/initramfs-tools/modules || echo meson_mx_sdhc >> /etc/initramfs-tools/modules
grep -qx loop /etc/initramfs-tools/modules || echo loop >> /etc/initramfs-tools/modules
update-initramfs -u -k "$K" >/dev/null 2>&1
lsinitramfs /boot/initrd.img-$K | grep -E 'looproot|sbin/losetup|meson-mx-sdhc|/loop.ko' 
# --- helper: write kernel/dtb/initrd to eMMC data partition ---
cat > /usr/local/sbin/emmc-write-boot <<'EOF'
#!/bin/sh
# Writes uImage / dtb / uInitrd into raw area at start of Android "data" partition on eMMC.
set -e
K=${1:-$(uname -r)}; E=/dev/mmcblk1; BASE=$((1800*1048576)); T=$(mktemp -d)
DTB=${DTB:-/boot/sd/dtb.img}
mkimage -A arm -O linux -T kernel -C none -a 0x00208000 -e 0x00208000 -n linux -d /boot/vmlinuz-$K $T/uImage >/dev/null
mkimage -A arm -O linux -T ramdisk -C none -a 0 -e 0 -n initrd -d /boot/initrd.img-$K $T/uInitrd >/dev/null
[ $(stat -c%s $T/uImage) -le 8388608 ] && [ $(stat -c%s $T/uInitrd) -le 50331648 ]
dd if=$T/uImage  of=$E bs=1M seek=1800 conv=fsync status=none
dd if=$DTB       of=$E bs=1M seek=1808 conv=fsync status=none
dd if=$T/uInitrd of=$E bs=1M seek=1816 conv=fsync status=none
cmp -n $(stat -c%s $T/uImage) $T/uImage $E -i 0:$BASE && echo "uImage ok"
cmp -n $(stat -c%s $T/uInitrd) $T/uInitrd $E -i 0:$((BASE+16*1048576)) && echo "uInitrd ok"
rm -rf $T
EOF
chmod +x /usr/local/sbin/emmc-write-boot
command -v mkimage >/dev/null || DEBIAN_FRONTEND=noninteractive apt-get install -y -qq u-boot-tools >/dev/null 2>&1
echo SETUP_OK
