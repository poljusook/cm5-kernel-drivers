#!/bin/sh
# Rebuild the kbuild host programs for the build machine and put them in
# place of the arm64 binaries from the RPi linux-kbuild package.
#   $1 kernel source tree   $2 installed kbuild dir   $3 kernel .config
set -eu
SRC=$1 KB=$2 CFG=$3
MAKEARGS="ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- CC=aarch64-linux-gnu-gcc-14 -j$(nproc)"

cd "$SRC"
cp "$CFG" .config
make $MAKEARGS olddefconfig
# "scripts" builds fixdep, kconfig/conf, kallsyms and genksyms;
# "modules_prepare" adds scripts/mod/modpost.
make $MAKEARGS scripts modules_prepare
for t in scripts/basic/fixdep scripts/mod/modpost scripts/genksyms/genksyms; do
    file "$t" | grep -q 'ELF.*x86-64' || { echo "missing host tool $t" >&2; exit 1; }
done

# Standalone helpers that "make scripts" does not cover for this config.
HCFLAGS="-O2 -I$SRC/scripts -I$SRC/scripts/include -I$SRC/tools/include"
gcc $HCFLAGS -o scripts/unifdef      scripts/unifdef.c
gcc $HCFLAGS -o scripts/recordmcount scripts/recordmcount.c || true
gcc $HCFLAGS -o scripts/sign-file    scripts/sign-file.c   -lcrypto || true
gcc $HCFLAGS -o certs/extract-cert   certs/extract-cert.c  -lcrypto || true

# Debian ships modpost as a wrapper around per-ELF-class binaries; the
# upstream modpost handles all classes itself.
rm -f "$KB"/scripts/mod/modpost.real-*
# objtool and resolve_btfids are unused: arm64 has no objtool and this
# kernel has no CONFIG_DEBUG_INFO_BTF.
rm -rf "$KB/tools/objtool" "$KB/tools/bpf"

cd "$KB"
find . -type f | while read -r f; do
    file "$f" | grep -q 'ELF.*ARM aarch64' || continue
    if [ -f "$SRC/$f" ] && file "$SRC/$f" | grep -q 'ELF.*x86-64'; then
        install -m 0755 "$SRC/$f" "$f"; echo "rebuilt  $f"
    else
        rm -f "$f"; echo "removed  $f (not needed for module builds)"
    fi
done
