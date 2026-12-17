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

## Adding a module

Create `modules/<name>/` with the sources and a `Kbuild` file (`obj-m := <name>.o`).
`modules/hello` is the minimal example.

## When the kernel changes

If the image moves to a new kernel package, update `KVER`, `PKGVER` and the `SHA_*`
checksums in `docker/Dockerfile`, and `KVER`/`IMAGE` in `Makefile`. Then run `make image`.
