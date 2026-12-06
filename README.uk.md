# Minix Neo X8-H (Amlogic S812): Debian без екрана, з eMMC

[English version](README.md)

Дата: 2026-12-06. Результат: **Debian 13 (trixie)**, ядро Debian `6.12.117+deb13-armmp`, запуск з **eMMC** без SD-картки, **SSH через Ethernet**.

> Готовий стиснутий образ для SD-картки (`neo-x8h-debian.img.xz`) та завантажувальні файли доступні у **[GitHub Releases](../../releases)**.

## Структура репозиторію

| Шлях | Що всередині |
|---|---|
| `dts/` | `meson8m2-minix-neo-x8h.dts` / `.dtb` (**робочий DTB**), а також базовий `meson8m2-mxiii-plus.dts` для порівняння |
| `drivers/meson-mx-sdhc/` | вихідний код драйвера eMMC `meson-mx-sdhc` з ядра Linux `v6.12.117` + `Kbuild` та інструкція зі збирання |
| `uboot/` | `aml_autoscript.txt` (для SD) та `aml-emmc.txt` (скрипт u-boot для запуску з SD і eMMC) |
| `initramfs/` | `hooks/looproot`, `scripts/local-top/looproot` та список модулів `modules` для монтування rootfs з raw-зміщення на eMMC |
| `scripts/` | `mkimg.sh` (збирає образ SD у Docker), `setup-emmc.sh`, `emmc-write-boot`, а також `diagnostics/` (`bootlog`, `bootlog.service`, `extra.sh`) |

## Швидкий старт (запуск із SD-картки)

1. Завантажте `neo-x8h-debian.img.xz` з [Releases](../../releases) (або зберіть образ самостійно через `scripts/mkimg.sh`).
2. Розпакуйте та запишіть на SD-картку:
   ```bash
   xz -d neo-x8h-debian.img.xz
   sudo dd if=neo-x8h-debian.img of=/dev/sdX bs=4M status=progress conv=fsync
   ```
3. Вставте SD-картку в приставку (без підключеного USB-кабелю до ПК, інакше спрацює режим прошивки `1b8e:c003`).
4. Затисніть кнопку **Reset** (зубочисткою) і подайте живлення, щоб u-boot виконав `aml_autoscript` і зберіг `bootcmd`.
5. Вхід по SSH (IP береться через DHCP роутера):
   - **Логін:** `root`
   - **Пароль:** `linux` (**обов'язково змінити!**)
   - Для готового релізного образу перегенеруйте хост-ключі SSH при першому вході: `rm -f /etc/ssh/ssh_host_* && dpkg-reconfigure openssh-server`.

## Хронологія: що пробували і чому не працювало

1. **ADB у Android** (`18d1:4e12`): статус `unauthorized`. Дозвіл натискається на екрані, а екрана не було.
2. **Старий LibreELEC (2017) з SD-картки** + зубочистка: перший `aml_autoscript` записав у u-boot `bootcmd`, який спершу шукає SD-картку. Сам LibreELEC на цій платі зависав.
3. **Зубочистка при підключеному USB** відправляла приставку в режим прошивки Amlogic (`1b8e:c003`), а не на SD.
4. **Готового образу Armbian для S812 не знайшли**: сайт `users.armbian.com/balbes150` не відповідав, форум Armbian блокував автоматичний доступ. Тому зібрали власний Debian: `mmdebstrap` у Docker + `qemu-user-static`, ядро Debian `armmp`.
5. **Запуск власного образу:** ядро, initrd і DTB з SD завантажились одразу. Перевірили за `Mount count: 1` у ext4, бо екрана немає. А **мережі не було**. Далі мережу налагоджували через `bootlog.txt`: systemd-сервіс записує `ip a`/`dmesg`/journal на FAT-розділ.
   - **bootlog-1:** Ethernet `deferred probe`, бо драйвер живлення `meson_ee_pwrc` падав з `-5`, а саме на ньому висить живлення пам'яті Ethernet.
   - **bootlog-2:** без `power-domains` лінк є, а пакетів немає. PHY визначився як **SMSC LAN8720 (RMII)**, хоча DTB від MXIII Plus задає RGMII.
   - **bootlog-3/4:** у режимі RMII система «зависала» на ~12 с. Як з'ясувалось пізніше, зависав **GPU (lima)**, а не Ethernet.
   - **bootlog-5:** прибрали з `pwrc` тактовий сигнал `vpu`, і `pwrc` запрацював. Видно справжню причину зависань: `imprecise external abort` у `lima_pmu_suspend`. Ethernet у RMII: `NO-CARRIER`.
   - **bootlog-6:** `MPLL2` налаштовано на 50 МГц, лінк піднявся, але пакетів досі немає.
   - **bootlog-7** (з `ethtool`/статистикою): TX 12, **RX 0**. `mpll2` вимкнений, а лінк є, отже PHY має власний кварц і сам видає 50 МГц. Обв'язка `meson8b-dwmac` у режимі RMII вмикає генератор тактового сигналу процесора і заважає прийому.
   - **Рішення:** обв'язка `amlogic,meson6-dwmac` (не чіпає тактування), RMII, 4-бітна група пінів, `pwrc` без `vpu`, GPU вимкнено. **Мережа запрацювала.**
6. **eMMC:** у ядрі Debian немає `MMC_MESON_MX_SDHC`. Модуль зібрали окремо на самій приставці з вихідного коду `v6.12.117`.
   - Перший запуск знайшов SDIO-карту, тобто Wi-Fi: SDHC був на пінах порту A. Перевели на **порт C** (`sdxc_*_c`, 8 біт), і з'явився `mmcblk1`, 14,6 ГБ.
   - На 50 МГц запис давав `Failed to poll for CMD_BUSY while processing CMD25`. На **25 МГц без high-speed** тест запису й читання 256 МБ пройшов без помилок.
7. **Розмітка eMMC:** сектор 0 займає таблиця Amlogic **MPT** (не MBR!): reserved 0, cache 72M, env 592M, logo 608M, recovery 648M, misc 688M, boot 728M, system 768M, **data 1800M (12,8 ГБ)**. MBR не писали, щоб не зламати MPT.
8. **u-boot і його налаштування (env) лежать на SPI NOR (2 МБ)**, а не на eMMC: env на зміщенні `0x100000`, розмір `0x10000`, CRC32. `fw_setenv`/`flash_erase` з Linux на SPI нічого не пишуть, флешка лишається незмінною. Тому налаштування змінювали скриптом `aml_autoscript` із SD + зубочисткою.
9. **Запуск з eMMC:** u-boot читає ядро, DTB та initrd через `mmc read` (три варіанти команди по черзі) з розділу `data`. initramfs-скрипт `looproot` підключає ext4 на зміщенні 1864 МБ як `/dev/loop0`.

## Підсумкова схема запуску

```text
SPI NOR: u-boot + env
  bootcmd = run start_linux; run start_emmc; run storeboot
    start_linux : SD (FAT): uImage, uInitrd, dtb.img            → root=LABEL=rootfs
    start_emmc  : eMMC raw: 1800M uImage, 1808M dtb, 1816M uInitrd
                  root=/dev/loop0 looproot=emmc:1954545664     → ext4 "emmcroot" @1864M
```

## Зміни DTB відносно `meson8m2-mxiii-plus.dtb`

- `ethernet@c9410000`: `compatible = "amlogic,meson6-dwmac"`, `reg = <... 0xc1108108 0x4>`, тільки тактовий сигнал `stmmaceth`, `phy-mode = "rmii"`, без `reset-gpios` на PHY, `power-domains` залишено.
- пін-група `ethernet`: без `eth_txd2/3`, `eth_rxd2/3`.
- `power-controller` (`pwrc`): прибрано `clocks/assigned-clocks` для `vpu`.
- `gpu@c0000`: `status = "disabled"`.
- `mmc@8e00` (SDHC): нова пін-група `sdxc-c-emmc`, `bus-width = 8`, `max-frequency = 25 МГц`, `no-sdio`, `no-sd`, без `mmc-pwrseq`.
- `spi@8c80`: увімкнено, `flash@0` типу `jedec,spi-nor`, пін-група `nor`.

## Обслуговування

- **Оновлення ядра** зламає запуск з eMMC, поки не перезібрано модуль `meson-mx-sdhc` (`drivers/meson-mx-sdhc/`, `make -C /lib/modules/<ver>/build M=$PWD`, `.ko` покласти в `/lib/modules/<ver>/updates/`, `depmod -a`). Після цього виконати `update-initramfs -u` і `/usr/local/sbin/emmc-write-boot <ver>`. Або заморозити ядро: `apt-mark hold linux-image-armmp`.
- **Нова версія DTB:** `DTB=/path/meson8m2-minix-neo-x8h.dtb /usr/local/sbin/emmc-write-boot`.
- **Аварійний запуск:** вставити SD-картку з `neo-x8h-debian.img`, бо SD має пріоритет.
- **Відновлення u-boot/env:** з Linux на SPI записати не вийде, потрібен програматор або USB Burning Tool.
