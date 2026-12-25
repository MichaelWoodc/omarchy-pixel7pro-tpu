#!/bin/bash
# SPDX-License-Identifier: MIT
# Build the SMB/CIFS client as an out-of-tree module, for a kernel that was
# built without CONFIG_CIFS (it only needs the kernel's build output).
#   build-cifs-module.sh KERNEL_SOURCE KERNEL_OUT MODULE_DIR
# Run it where the kernel was built, with the same clang on PATH.
set -euo pipefail
src=$(realpath "$1") out=$(realpath "$2") dir=$(realpath -m "$3")
mkdir -p "$dir/fs/nls"
cp "$src"/fs/{internal,mount,pnode}.h "$dir/fs/"
cp "$src"/fs/nls/{nls_ucs2_data.h,nls_ucs2_utils.c,nls_ucs2_utils.h,nls_utf8.c} "$dir/fs/nls/"
echo 'obj-m += nls_ucs2_utils.o nls_utf8.o' > "$dir/fs/nls/Makefile"
cp -r "$src/fs/smb" "$dir/fs/"; rm -rf "$dir/fs/smb/server"
echo 'obj-m += fs/nls/ fs/smb/common/ fs/smb/client/' > "$dir/Kbuild"
make -j"$(nproc)" -C "$out" ARCH=arm64 LLVM=1 M="$dir" CONFIG_SMBFS=m CONFIG_CIFS=m modules
find "$dir" -name '*.ko'
