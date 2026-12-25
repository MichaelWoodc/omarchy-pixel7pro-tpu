#!/bin/bash
# SPDX-License-Identifier: MIT
# Run ON the phone as root, from a folder holding the build output (REBUILD.md,
# step 6). Installs the modules and TPU files beside the running system. It does
# not touch the boot partitions, start the TPU, or reboot.
#   stage-on-phone.sh KERNEL_RELEASE
set -euo pipefail
r=$1 stage=$PWD tpu=/var/lib/omamobile-tpu fw=/usr/lib/firmware/updates/google
[[ $r != "$(uname -r)" ]] || { echo "$r is the running kernel: refusing to replace its modules"; exit 1; }
tar --zstd -C /usr/lib/modules -xf "modules-$r.tar.zst"
mkdir -p "/usr/lib/modules/$r/updates"
tar -C "/usr/lib/modules/$r/updates" -xzf updates.tgz
chown -R root:root "/usr/lib/modules/$r"; depmod -a "$r"
# the omamobile-tpu package's files, and the modprobe.d file that keeps udev off janeiro
tar -tzf omamobile-tpu-files.tgz | grep -v '/$' | sed 's#^\.##' > /root/omamobile-tpu-files.txt
tar -C / --no-overwrite-dir -xzf omamobile-tpu-files.tgz
systemd-sysusers; id omamobile-tpu
# Google's files, taken from your own factory image
mkdir -p "$tpu" x "$fw"; tar -C x -xzf tpu-private.tgz
(cd x/root && sha256sum --quiet -c "$stage/x/MANIFEST")
rm -rf "$tpu/chroot.new" "$tpu/selftest"
mv x/root "$tpu/chroot.new"; touch "$tpu/chroot.new/.omamobile-tpu-pending"
mv x/selftest "$tpu/"; cp x/firmware/edgetpu-janeiro.fw "$fw/"
systemctl daemon-reload
for m in cifs max77759_charger janeiro; do modinfo -k "$r" -n "$m"; done
echo "Staged. The first two should be under updates/. Next: write-boot-images.sh"
