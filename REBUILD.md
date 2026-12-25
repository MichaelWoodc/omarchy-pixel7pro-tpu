# Rebuild from zero

Every step we used to get from a stock Pixel 7 Pro to a phone with the TPU, USB 3, NAS mounts and a 75% charge limit. The two phones were done in October and December 2026. The commands are the ones we ran, with our own paths and names taken out. The guide as a whole has not been replayed from a blank phone.

**Unlocking erases the phone. Flashing can leave it unable to boot.** Read [Omamobile's safety rules](https://github.com/omamobile/omamobile/blob/main/CONTRIBUTING.md) first. Write only to slot B and `userdata`, and never copy calibration data or kernel modules between phones.

## Exact versions

| Part | Version |
|---|---|
| Kernel base | linux-omamobile `00860bdedea46569f43602dd24fd1ca00ecb8e96` (7.3.0-rc6) |
| Kernel TPU series | [linux-omamobile#349](https://github.com/omamobile/linux-omamobile/pull/349) at `495cbd3ba6fcb259983e680a17d10cb772941203`, 21 commits |
| Userspace | [omamobile#1258](https://github.com/omamobile/omamobile/pull/1258) at `12a367004bf2a42fd0ab257363e3753d12885bd4` |
| Compiler | clang r596125, fetched by `tools/fetch-toolchain` |
| Factory image for the TPU files | `cheetah-cp2a.260705.006`, SHA-256 `23d564ad5d0db2d04fa4bbde43930c9b0f8e570a51e8090c8d37c71dc96a2c0c` |
| Resulting kernel | `7.3.0-rc6-tpu1-omamobile-push1-g<commit>` |

Check the two pull requests first. If they are merged, use the released Omamobile instead and skip to step 8.

## 1. Install Omamobile

Follow Omamobile's own [installation guide](https://github.com/omamobile/omamobile/blob/main/docs/INSTALL.md). In short: unlock the bootloader, make sure both slots hold matching bootloaders, write the five slot B images and `userdata`, then run its provisioning with a factory image. Before going further, back up the phone's own calibration partitions and keep them private.

## 2. Build machine

We used Arch Linux in WSL2 with Docker. The kernel builds in the `omamobile-build:24.04` container from Omamobile's `docker/` folder. A full build took about 10 minutes with 16 jobs.

```sh
git clone https://github.com/omamobile/omamobile.git ~/omamobile-tpu
cd ~/omamobile-tpu
git fetch origin pull/1258/head && git checkout 12a367004bf2a42fd0ab257363e3753d12885bd4
git clone https://github.com/omamobile/linux-omamobile.git ~/omamobile-kernel/wt-tpu
cd ~/omamobile-kernel/wt-tpu
git fetch origin pull/349/head && git checkout -b omamobile-tpu 495cbd3ba6fcb259983e680a17d10cb772941203
```

## 3. Kernel

```sh
# USB 3, pick one:
#  a) #376, faster and more complete (phone 2 runs this). Also needs the modprobe file in the README.
git fetch origin pull/376/head && git cherry-pick 93202c01f..02d5a2251
#  b) our simple patch (phone 1 runs this):
# git apply ~/omarchy-pixel7pro-tpu/patches/0001-gs201-usb3-superspeed.patch
echo "-tpu1" > localversion-tpu
git add -A && git commit -m "local: USB3 on the TPU kernel"

cd ~/omamobile-tpu && tools/fetch-toolchain && mkdir -p logs
cat > omamobile.local.conf <<'C'
DEVICE=cheetah
SRC_DIR="$HOME/android"
KERNEL_BASE="$HOME/omamobile-kernel"
KERNEL_DIR="$KERNEL_BASE/wt-tpu"
KERNEL_OUT="$KERNEL_BASE/out-tpu"
JOBS=16
export DEVICE SRC_DIR KERNEL_BASE KERNEL_DIR KERNEL_OUT JOBS
C
for s in kernel modules initramfs images; do bin/omamobile $s > logs/$s.log 2>&1 || { tail -25 logs/$s.log; break; }; done
cat ~/omamobile-kernel/out-tpu/include/config/kernel.release
```

The release name must differ from the kernel on the phone, or the new modules would overwrite the ones in use. That is what `localversion-tpu` is for.

Check the images before you trust them:

```sh
o=~/omamobile-kernel/out-tpu; T=~/.cache/omamobile/toolchain
for i in boot init_boot; do python3 $T/avb/avbtool.py verify_image --image $o/images/$i.img --key $T/avb/test/data/testkey_rsa4096.pem | tail -1; done
for n in janeiro@1ce00000 sysmmu@1cc40000 system-controller@18060000/power-domain@2900; do echo "$n $(fdtget $o/images/cheetah-overlaid.dtb /soc@0/$n status)"; done
```

## 4. Extra modules

These must be rebuilt for every new kernel. If they are missing, NAS mounts fail and the charge limit is gone.

- **SMB/CIFS:** [build-cifs-module.sh](scripts/build-cifs-module.sh)
- **75% charge limit:** in a separate folder, copy `drivers/power/supply/max77759_charger.c` from the kernel, apply [patch 3](patches/0003-max77759-75-percent-limit.patch), and build with `obj-m += max77759_charger.o`.

Run both in the build container, with the same clang. Put the stripped `.ko` files in `updates/cifs-nas/` and `updates/omamobile-charge-limit/`, then pack:

```sh
tar -C updates --owner=0 --group=0 -czf updates.tgz .
```

## 5. TPU files

```sh
cd ~/omamobile-tpu; umask 022; P=~/android/private-tpu
tools/tpu-provision --build-only -o $P --factory cheetah-cp2a.260705.006-factory-*.zip
export PATH=~/.cache/omamobile/toolchain/clang-r596125/bin:$PATH
make -B -C packages/omamobile-tpu/bionic
packages/omamobile-tpu/install $P/pkg
packages/omamobile-tpu/test/all
mkdir -p $P/pkg/etc/modprobe.d
cp packages/omamobile-device-cheetah/vendor/modprobe.d/omamobile-tpu.conf $P/pkg/etc/modprobe.d/
tar -C $P/pkg --owner=0 --group=0 -czf omamobile-tpu-files.tgz .
tar -C $P --owner=0 --group=0 -czf tpu-private.tgz root MANIFEST firmware selftest
```

`tpu-private.tgz` holds Google's files. Do not publish it.

## 6. Put it on the phone

Copy these to one folder on the phone, over Wi-Fi SSH so that a USB problem can't cut you off: `modules-<release>.tar.zst`, `updates.tgz`, `omamobile-tpu-files.tgz`, `tpu-private.tgz`, the five images in `images/` with a `SHA256SUMS`, and the two scripts.

```sh
pacman -S --needed python-numpy python-pillow diffutils
./stage-on-phone.sh <release>
```

**Save the phone's current boot images on the computer now.** They are your way back. For each of `boot init_boot vendor_boot vendor_kernel_boot dtbo`, find the partition named `<name>_b` in `/sys/block/sda/sda*/uevent`, copy it off with `dd`, and compare checksums.

**Keep the old kernel's modules too.** Arch's `linux-modules-cleanup.service` moves them away on the first boot of the new kernel, and the boot after that deletes them. This happened to one of our phones. Without them the old kernel has no Wi-Fi driver.

```sh
systemctl mask linux-modules-cleanup.service
```

Then, inside `images/`:

```sh
../write-boot-images.sh     # writes slot B, reads it back, does not reboot
systemctl reboot            # only if all five matched
```

## 7. First boot

```sh
uname -r
systemctl start omamobile-tpu-stack && omamobile-tpu-selftest
systemctl enable omamobile-tpu-stack      # only after the test passes
modinfo -n cifs max77759_charger          # both should be under updates/
```

Never unload and reload `janeiro` in one boot. Hold off on `omarchy update` until you know it won't replace this kernel.

## 8. USB 3

Copy a few GB to the phone. If it stalls at 10 Gbps, try a certified 10 Gbps cable first. If that does not help, try the 5 Gbps service described in the [README](README.md#phone-2-stalls-at-10-gbps). If the link comes up as USB 2, turn the plug over at the phone.

## 9. GPU limit

Without a fan, leave the limit at 572 MHz. With one, raise it and watch the temperature. To keep a setting across reboots, set `gs201_gpu_max_khz` for `clk_acpm` in a file in `/etc/modprobe.d/` that sorts after `omamobile-acpm.conf`. We have only changed it while running.

## Going back

Boot to Fastboot Mode (phone off, then hold Volume Down and Power) and flash the images you saved:

```sh
for p in boot init_boot vendor_boot vendor_kernel_boot dtbo; do fastboot flash ${p}_b ${p}_b.img; done
fastboot --set-active=b && fastboot reboot
```

Before you flash, check that the old kernel's folder is still in `/usr/lib/modules`. We have not needed to go back yet, so this is untested on a phone.
