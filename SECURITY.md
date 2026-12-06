# Security Policy

## Default Credentials & SSH Keys

- Images built with `scripts/mkimg.sh` and pre-built release images use a default `root` password (`linux`) with `PermitRootLogin yes` so the headless device is reachable on first boot.
- **Change the `root` password immediately** after your first SSH login (`passwd`) and consider switching to SSH key-only authentication (`PermitRootLogin prohibit-password`).
- If you flash the pre-built release image (`neo-x8h-debian.img.xz`), **regenerate the SSH host keys** on first boot so your device does not share keys with the release image:
  ```bash
  rm -f /etc/ssh/ssh_host_*
  dpkg-reconfigure openssh-server
  ```

## Diagnostics (`bootlog.service`)

- The optional `bootlog` service writes network state, `dmesg`, and recent journal logs to `bootlog.txt` on the unencrypted FAT32 `BOOT` partition for headless debugging.
- Once your setup is stable, you can disable it:
  ```bash
  systemctl disable --now bootlog.service
  ```

## Reporting a Vulnerability

If you discover a security issue in the build scripts, initramfs hooks, or release artifacts, please open a [GitHub Security Advisory](../../security/advisories/new) or file an issue in this repository.
