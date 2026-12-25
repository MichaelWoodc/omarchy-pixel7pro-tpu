#!/bin/bash
# SPDX-License-Identifier: MIT
# Run ON the phone as root, from a folder holding the five boot images and
# SHA256SUMS. Writes slot B only, reads every image back, and never reboots.
# Copy the current images off the phone first: that is your way back.
set -euo pipefail
parts=(boot init_boot vendor_boot vendor_kernel_boot dtbo)
sha256sum -c --quiet SHA256SUMS
tr '\0' ' ' </proc/device-tree/compatible | grep -q google,gs201-cheetah || { echo "not a Pixel 7 Pro"; exit 1; }
grep -q 'slot_suffix = "_b"' /proc/bootconfig || { echo "not running from slot B"; exit 1; }
declare -A dev
for p in "${parts[@]}"; do
  for s in /sys/block/sda/sda*; do
    grep -qx "PARTNAME=${p}_b" "$s/uevent" 2>/dev/null || continue
    [[ $(cat "$s/ro") == 0 ]] || { echo "${p}_b is read-only"; exit 1; }
    (($(stat -c %s "$p.img") <= $(cat "$s/size") * 512)) || { echo "$p.img is too big"; exit 1; }
    dev[$p]=/dev/${s##*/}
  done
  [[ -n ${dev[$p]:-} ]] || { echo "no ${p}_b"; exit 1; }
done
for p in "${parts[@]}"; do dd if="$p.img" of="${dev[$p]}" bs=1M conv=fsync status=none; done
sync; echo 3 > /proc/sys/vm/drop_caches
for p in "${parts[@]}"; do
  want=$(sha256sum < "$p.img"); got=$(head -c "$(stat -c %s "$p.img")" "${dev[$p]}" | sha256sum)
  [[ $want == "$got" ]] || { echo "${p}_b does NOT match: do not reboot"; exit 1; }
  echo "${p}_b written and verified"
done
echo "All five match. Reboot when you are ready."
