# CM5 kernel drivers

Out-of-tree kernel modules for Raspberry Pi Compute Module 5 (Debian 13 trixie,
kernel `6.18.65+rpt-rpi-2712`, package `1:6.18.65-1+rpt1`).

## Build environment

Modules are cross-compiled in a docker image (`docker/Dockerfile`):

- base: `debian:trixie` with `aarch64-linux-gnu-gcc-14`, the same compiler the RPi kernel was built with;
- `linux-headers-6.18.65+rpt-rpi-2712` and `-common-rpi`, unpacked from archive.raspberrypi.com
  (checksums are pinned);
- `linux-kbuild-6.18.65+rpt`: the archive has this package for arm64 only, so its host
  programs (`fixdep`, `modpost`, `genksyms`, ...) are rebuilt for the build machine from
  `linux_6.18.65.orig.tar.xz`. Output modules are always aarch64.

Kernel features that affect modules: 16K pages, `CONFIG_MODVERSIONS=y`, no module signing,
no BTF.

## Usage

```
make image            # build the docker image (once, about 5 min)
make                  # build every module in modules/
make M=hello          # build one module
make load M=hello     # copy to the board, install into /lib/modules/<ver>/extra, depmod, modprobe
make shell            # shell in the build container
```

Board access: copy `local.mk.example` to `local.mk` (git-ignored) and set `BOARD=user@host` and
`SSH_KEY`, or pass them on the command line. The test board is the
[CM5 Development Kit](docs/cm5-devkit.md).

## Device tree overlays

Overlays live in `overlays/<name>-overlay.dts` and are built to `build/overlays/<name>.dtbo`
(preprocessed with `cpp` against the kernel's `dt-bindings`, compiled with `dtc -@`).

```
make dtbo                    # build all overlays
make dt-load OV=gpio-demo    # apply at runtime via configfs (lost on reboot)
make dt-unload OV=gpio-demo
make dt-install OV=gpio-demo # copy to /boot/firmware/overlays, add dtoverlay= to config.txt
make dt-uninstall OV=gpio-demo
```

Once the module is installed (`make deploy`), udev loads it automatically when a node with a
matching `compatible` appears, whether at boot or after `dt-load`.

## Modules

| Module | Description |
|---|---|
| `hello` | Minimal smoke test for the toolchain. |
| `gpio-demo` | Platform driver bound from the DT (`compatible = "cm5kd,gpio-demo"`, overlay `gpio-demo`). It blinks an LED on GPIO17 (header pin 11) and counts button edges via an IRQ on GPIO27 (pin 13, active low, pull-up). sysfs in `/sys/bus/platform/devices/gpio-demo/`: `blink_interval_ms`, `led`, `button`, `button_events`. Overlay parameters: `led_gpio`, `button_gpio`, `blink_ms`. |

Quick test of `gpio-demo`:

```
make deploy M=gpio-demo && make dt-load OV=gpio-demo
# on the board:
cd /sys/bus/platform/devices/gpio-demo
echo 100 | sudo tee blink_interval_ms   # faster blinking; 0 stops it
echo 1 | sudo tee led                   # LED on (stops blinking)
cat button button_events                # short pin 13 to GND (pin 14) to see events
```

## Adding a module

Create `modules/<name>/` with the sources and a `Kbuild` file (`obj-m := <name>.o`).
`modules/hello` is the minimal example, `modules/gpio-demo` + `overlays/gpio-demo-overlay.dts`
the example of a DT-bound driver.

## When the kernel changes

If the image moves to a new kernel package, update `KVER`, `PKGVER` and the `SHA_*`
checksums in `docker/Dockerfile`, and `KVER`/`IMAGE` in `Makefile`. Then run `make image`.
