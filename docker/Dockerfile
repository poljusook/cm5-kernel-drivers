# Cross-build environment for out-of-tree kernel modules targeting the
# Raspberry Pi CM5 running Debian 13 trixie.
#
# The kernel is the stock RPi package linux-image-6.18.65+rpt-rpi-2712.
# Its headers are installed for arm64. The RPi archive ships the kbuild host
# tools (fixdep, modpost, genksyms...) for arm64 only, so they are rebuilt here
# for the build host from the same kernel source.

ARG DEBIAN_RELEASE=trixie

# ---------------------------------------------------------------- base ----
FROM debian:${DEBIAN_RELEASE} AS base
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates curl xz-utils file make bc bison flex \
        gcc libc6-dev libelf-dev libssl-dev \
        gcc-14-aarch64-linux-gnu binutils-aarch64-linux-gnu \
        kmod python3 dwarves \
    && rm -rf /var/lib/apt/lists/*

# ------------------------------------------------------------ fetch -------
FROM base AS fetch
ARG RPI_POOL=http://archive.raspberrypi.com/debian/pool/main/l/linux
ARG KVER=6.18.65
ARG PKGVER=6.18.65-1+rpt1
ARG FLAVOUR=rpi-2712
ARG SHA_HEADERS=e2e40115b6d15be2b0b6a11d23b3bb7983d35d55aef8cd13fa916ffbb258b1df
ARG SHA_COMMON=86b94115efd79619cf707f98ad2bc0d0c844ab48eabd07627c2a417a0db63b12
ARG SHA_KBUILD=c55633ce095d058b7c9e85f9dcb622ff7dca4e7f54333f09720026e00bce311a
ARG SHA_ORIG=c92606f956f09dc50b5a0e2af9e86763fce27ada1647de97f8d1ac8cfc95801d
WORKDIR /fetch
RUN set -eu; \
    get() { curl -fsSL -o "$1" "${RPI_POOL}/$1"; echo "$2  $1" | sha256sum -c -; }; \
    get "linux-headers-${KVER}+rpt-${FLAVOUR}_${PKGVER}_arm64.deb" "${SHA_HEADERS}"; \
    get "linux-headers-${KVER}+rpt-common-rpi_${PKGVER}_all.deb"   "${SHA_COMMON}"; \
    get "linux-kbuild-${KVER}+rpt_${PKGVER}_arm64.deb"             "${SHA_KBUILD}"; \
    get "linux_${KVER}.orig.tar.xz"                                "${SHA_ORIG}"; \
    mkdir /rootfs; \
    for d in linux-*.deb; do dpkg-deb -x "$d" /rootfs; done; \
    mkdir /ksrc; tar -xJf "linux_${KVER}.orig.tar.xz" -C /ksrc --strip-components=1

# ------------------------------------------------------- host tools -------
FROM fetch AS hosttools
ARG KVER=6.18.65
ARG FLAVOUR=rpi-2712
COPY build-host-tools.sh /usr/local/bin/
RUN build-host-tools.sh /ksrc /rootfs/usr/lib/linux-kbuild-${KVER}+rpt \
        /rootfs/usr/src/linux-headers-${KVER}+rpt-${FLAVOUR}/.config

# ------------------------------------------------------------ final -------
FROM base
ARG KVER=6.18.65
ARG FLAVOUR=rpi-2712
COPY --from=hosttools /rootfs/usr/ /usr/
ENV KERNELRELEASE=${KVER}+rpt-${FLAVOUR} \
    KDIR=/usr/src/linux-headers-${KVER}+rpt-${FLAVOUR} \
    ARCH=arm64 \
    CROSS_COMPILE=aarch64-linux-gnu-
# Fail the image build if any kbuild helper is still a foreign-arch binary.
RUN set -eu; bad=0; \
    for f in $(find /usr/lib/linux-kbuild-${KVER}+rpt -type f); do \
        if file "$f" | grep -q 'ELF.*ARM aarch64'; then echo "foreign: $f"; bad=1; fi; \
    done; exit $bad
# Device tree overlay compiler (overlays/*.dts -> *.dtbo).
RUN apt-get update && apt-get install -y --no-install-recommends device-tree-compiler \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /src
