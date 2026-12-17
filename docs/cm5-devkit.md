# Target hardware: Raspberry Pi CM5 Development Kit (US)

Sources: the RPi CM5 datasheet (RP-008180-DS-7), the CM5 IO Board datasheet (RP-008182-DS-2),
the dev kit product brief (RP-008185-DS-5), and checks on the board on 2026-12-17.

## Kit contents

| Item | Notes |
|---|---|
| Compute Module 5 Wireless, 4 GB RAM, 64 GB eMMC (CM5104064) | board reports `Raspberry Pi Compute Module 5 Rev 1.0`, 4.0 GiB, eMMC 58.3 GiB |
| CM5 IO Board (CM5IO), fitted in the IO Case | 160 × 90 mm carrier |
| CM5 Cooler, Antenna Kit, 27 W USB-C PD PSU, 2 × HDMI cable, USB-A to USB-C cable | |

## SoC / module

- Broadcom **BCM2712**: 4 × Cortex-A76 (ARMv8.2-A) at 2.4 GHz, LPDDR4x with ECC.
- **RP1** southbridge, attached over internal PCIe. It provides the 40-pin GPIO bank, UART, I2C, SPI,
  PWM, I2S, PIO, ADC and Ethernet MAC. Register-level details are in the *RP1 peripherals* datasheet.
- PCIe Gen2 ×1 to the M.2 M-key socket (Gen3 is unsupported). Gigabit Ethernet uses a BCM54210PE PHY
  with IEEE 1588 PTP (`SYNC_OUT` is on J2 pin 6).
- Wi-Fi 802.11ac, BT 5.0/BLE, RTC (CR2032 socket on CM5IO), PWM fan header (4-pin JST-SH).

## GPIO (40-pin header) — RP1 bank 0

- 28 GPIOs (GPIO0–27). The I/O voltage is **3.3 V** by default (R5 fitted); 1.8 V needs R4 instead.
  Total load is limited to **50 mA** across all 28 pins. GPIO2/3 have 1.8 kΩ pull-ups.
- In Linux: `gpiochip0` = `pinctrl-rp1` (54 lines: header GPIO0–27 plus RP1-internal lines).
  `gpiochip10–13` are the BCM2712 `gpio-brcmstb` controllers on the SoC side.
- RP1 internal lines: GPIO34 = CAM_GPIO0 (camera power), GPIO35 = CAM_GPIO1,
  GPIO38/39 = I2C6, the MIPI0 camera/display I2C.

| Pin | Signal | Pin | Signal |
|---|---|---|---|
| 1 | 3V3 | 2 | 5V |
| 3 | GPIO2 (I2C1 SDA) | 4 | 5V |
| 5 | GPIO3 (I2C1 SCL) | 6 | GND |
| 7 | GPIO4 (GPCLK0) | 8 | GPIO14 (UART0 TX) |
| 9 | GND | 10 | GPIO15 (UART0 RX) |
| 11 | GPIO17 | 12 | GPIO18 (PWM0_2 / I2S SCLK) |
| 13 | GPIO27 | 14 | GND |
| 15 | GPIO22 | 16 | GPIO23 |
| 17 | 3V3 | 18 | GPIO24 |
| 19 | GPIO10 (SPI0 MOSI) | 20 | GND |
| 21 | GPIO9 (SPI0 MISO) | 22 | GPIO25 |
| 23 | GPIO11 (SPI0 SCLK) | 24 | GPIO8 (SPI0 CE0) |
| 25 | GND | 26 | GPIO7 (SPI0 CE1) |
| 27 | GPIO0 (ID_SD, HAT EEPROM) | 28 | GPIO1 (ID_SC) |
| 29 | GPIO5 | 30 | GND |
| 31 | GPIO6 | 32 | GPIO12 (PWM0_0) |
| 33 | GPIO13 (PWM0_1) | 34 | GND |
| 35 | GPIO19 (PWM0_3 / I2S WS) | 36 | GPIO16 |
| 37 | GPIO26 | 38 | GPIO20 (I2S DIN) |
| 39 | GND | 40 | GPIO21 (I2S DOUT) |

The full alt-function table (a0–a8) is in the CM5 datasheet, table 1. The peripherals that matter
for drivers:

- **UART** ×5: UART0 on 14/15 (+16/17 CTS/RTS), UART1 on 0/1, UART2 on 4/5, UART3 on 8/9, UART4 on 12/13.
- **I2C** ×4 on the header: I2C0 on 0/1 or 8/9, I2C1 on 2/3 or 10/11, I2C2 on 4/5 or 12/13,
  I2C3 on 6/7, 14/15 or 22/23.
- **SPI**: SPI0 (master, quad, 4 CS) on 7–11, SPI1 (master, 3 CS) on 16–21, SPI2/3/5 (master),
  and SPI4, which is **slave-only**.
- **PWM0** channels 0–3 on GPIO12/13/14/15 or 18/19. GPCLK0–2. I2S master + slave. PIO on every pin.

## CM5IO board specifics

- **J2** jumpers: 1-2 nRPIBOOT (boot from USB, for reflashing over the USB-C port with rpiboot),
  3-4 EEPROM write-protect, 6 SYNC_OUT (PTP), 12 PMIC_ENABLE, 13-14 external wake/shutdown button.
- **J3** (not fitted): pin 1 to GND disables Wi-Fi, pin 3 to GND disables BT.
- **J6**: routes the I2C signals for CAM/DISP 1 through the GPIO header (needed when using that connector).
- USB 3.0 ×2 (1.2 A combined), USB 2.0 Type-C (data/rpiboot), 2 × HDMI 2.0, 2 × MIPI 4-lane DSI/CSI (22-pin).
- Power: USB-C PD, 5 V/5 A (with a smaller PSU, set `PSU_MAX_CURRENT=5000` in the EEPROM config), or 5 V on J8.
  PoE needs a HAT.

## Current state of the board image (as of 2026-12-17)

- `config.txt` enables only the UARTs (`enable_uart=1`, `enable_rp1_uart=1`). There is no
  `dtparam=i2c_arm`/`spi`, so **no I2C bus is registered** and there is no header SPI and no PWM.
- `/dev/ttyAMA0` = UART0 on GPIO14/15; `/dev/ttyAMA10` = BCM2712 debug UART.
- `/dev/spidev10.0` is the BCM2712 SPI controller (`107d004000.spi`), not a header bus. Don't use it.
- hwmon: `cpu_thermal`, `rp1_adc`, `rpi_volt`. RTC: `rtc0`.
- The bootloader EEPROM is from 2026-05-11, and `rpi-eeprom-update` reports that an update is available.
