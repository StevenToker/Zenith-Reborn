# Zenith Kernel

Custom kernel for **POCO X8 Pro Max / Redmi Turbo 5 Max (`dash`)**.

By **@dv_Achraf** (Telegram).

| | |
|---|---|
| Version | **v1.0** |
| Linux | **6.6.118** |
| Root | KernelSU-Next |
| ROM | HyperOS 3 (Android 16) |

## Features

- Based on the stock HyperOS kernel (6.6.118)
- ColorOS ports support
- Power profile: less heat, better battery
- Baseband-guard: protects critical partitions from root apps
- KernelSU-Next built in, with SuSFS support
- Flash with Kernel Flasher or recovery
- Kernel name: `6.6.118-Zenith-v1.0`

## Zenith Control

Bypass charging module for KernelSU / Magisk:

- Manual on/off
- Auto in games (games are detected automatically)
- Charge limit (default 80%)
- Low battery guard
- WebUI in KernelSU Manager

## Zenith Performance

Performance mode module for KernelSU / Magisk:

- Off / Auto in games / On (games are detected automatically)
- Adjustable CPU minimum speed (the maximum is not changed)
- Heat guard
- One game list shared with Zenith Control
- WebUI in KernelSU Manager

## Download

See **Releases**.

## Flash

1. Bootloader unlocked. **Keep your stock `boot.img`** (same ROM version) on a PC.
2. Flash the zip with **Kernel Flasher** or a custom recovery.
3. If it does not boot: `fastboot flash boot boot.img`.

Only for dash.

## License

GPL-2.0, same as the Linux kernel.
