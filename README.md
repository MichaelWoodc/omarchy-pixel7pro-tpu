# Edge TPU on a Pixel 7 Pro running Omarchy

Notes, patches and measurements from getting the Tensor G2's Edge TPU ("Janeiro") working on two Pixel 7 Pros (`cheetah`, gs201) that run [Omamobile](https://github.com/omamobile/omamobile) (Arch Linux ARM with Omarchy) and no Android.

**Status, 2026-12-25:** the TPU works on both phones. USB 3 works at 10 Gbps on both phones with a good cable. Phone 2 stalled until we changed the cable.

## Whose work this is

The TPU support is not ours. It comes from two pull requests by robertzas that were open when this was written:

- kernel: [omamobile/linux-omamobile#349](https://github.com/omamobile/linux-omamobile/pull/349)
- userspace: [omamobile/omamobile#1258](https://github.com/omamobile/omamobile/pull/1258) (`omamobile-tpu`, `tools/tpu-provision`)

This repo covers how we put them on phones that were already installed, what we added, and what we measured. Most of the work was done with Claude Code.

To do it all again from a blank phone, follow [REBUILD.md](REBUILD.md).

## Results

| Check | Phone 1 | Phone 2 |
|---|---|---|
| `omamobile-tpu-selftest`, 20 runs | pass, score 0.788 | pass |
| Median time per run on the TPU | 1.24 ms | 1.05 ms |

An 8-bit PP-OCRv5 mobile text reader, on phone 1:

| Model | Input | Time on the TPU |
|---|---|---|
| Detection | 736x992 | about 9 to 11 ms |
| Recognition | 48x320 | about 3 to 4 ms |

On one real photo, 99.9% of the output values were identical to the same models run on a PC. The 8-bit reader is not good enough to use: on 200 photos it got 0 house numbers right, against 9 to 15 for the normal version. Even on clean printed numbers it drops digits, also when the 8-bit file runs on a PC. The speed is real, but the conversion needs work.

## What we did

1. **Used the kernel the TPU series was tested on.** Our installed kernel was older and lacked two things the TPU needs: the `pd_tpu` power domain code and the ACPM thermal zones. Moving the series to the old kernel would have meant running the TPU without its heat limit. We checked out #349 as it is and put our patches on top.
2. **Built it** with `bin/omamobile kernel`, `modules`, `initramfs` and `images` from the #1258 tree. Its kernel config already has the TPU options.
3. **Rebuilt our out-of-tree modules** for the new kernel: SMB/CIFS ([script](scripts/build-cifs-module.sh)) and the charge limit (patch 3). Without this, NAS mounts fail after the reboot.
4. **Took Google's TPU files from our own factory image:** `tools/tpu-provision --build-only --factory cheetah-cp2a.260705.006-factory-*.zip`. Google's files are not in this repo, and you need your own copy.
5. **Staged everything over Wi-Fi SSH.** The new modules go in their own `/usr/lib/modules/<release>`, so the running system is not affected.
6. **Saved the current boot images**, wrote the new ones to slot B, and read each one back before rebooting ([script](scripts/write-boot-images.sh)).
7. **Started the stack:** `systemctl start omamobile-tpu-stack`, then `omamobile-tpu-selftest`. We enabled it at boot only after it passed.

### Things that tripped us up

- Installed by hand, the tools also need `python-numpy`, `python-pillow` and `diffutils`. Our phones had none of the Python ones, and one had no `cmp`.
- `tpu-provision` run under `umask 077` leaves files that the `omamobile-tpu` user can't read. Use `umask 022`, or `chmod -R a+rX` the tree.
- An older `omamobile-device-cheetah` does not blacklist `janeiro`. Add that file before the first boot, because udev must not load the driver before Trusty and GSA are up.
- Never unload and reload `janeiro` in one boot.

## Patches

All three apply to #349's head, `495cbd3ba`.

| Patch | What it does | State |
|---|---|---|
| [0001](patches/0001-gs201-usb3-superspeed.patch) | USB 3 device mode on gs201, settings from Google's GPL driver. One cable orientation only | Works, experimental. [#376](https://github.com/omamobile/linux-omamobile/pull/376) is more complete and handles both orientations: prefer it |
| [0002](patches/0002-f_ncm-restart-tx-timer.patch) | Backport of Linux [`78585f90feb3`](https://github.com/torvalds/linux/commit/78585f90feb3bbaf3b1c642294c8c47e451dc3cf): a busy USB network link can leave small packets stuck | Built, not tested on a phone. It does not look like the cause of phone 2's stall (see [USB 3](#usb-3)). See also [#225](https://github.com/omamobile/linux-omamobile/pull/225) |
| [0003](patches/0003-max77759-75-percent-limit.patch) | Stops charging at 75% and resumes at 70%, for phones that stay plugged in. The temperature guard still applies | In use on both phones |

## GPU speed and heat

Omamobile caps the Mali-G710 at 572 MHz of 848 because older kernels could not slow it down when hot. This kernel can, from 75 C. The limit can be changed while running:

```sh
echo 762000 > /sys/module/clk_acpm/parameters/gs201_gpu_max_khz   # steps: 572000 701000 762000 848000
```

Measured on phone 2 with three copies of [gpu-load.py](scripts/gpu-load.py) running. No run gave a wrong answer.

| Limit | Cooling | Total speed | Peak | Slowed itself? |
|---|---|---|---|---|
| 848 MHz | none, phones stacked | 5.1 runs/s | 73 C | yes, within 9 s, to 400-510 MHz |
| 848 MHz | strong fan, 1 min | 6.6 runs/s | 72 C | no |
| 572 MHz | strong fan, 1 min | 5.5 runs/s | 65 C | no |
| 762 MHz | open air | not measured | 74 C | yes, after 95 s |
| 701 MHz | open air | not measured | 74 C | yes, after 125 s |
| 572 MHz | open air | not measured | 74 C | yes, after 7 min |
| 510 MHz | open air | not measured | 73 C | no, level after 4 min |

Without cooling, a higher limit is slower under steady load. Temperatures are readings taken every few seconds.

## USB 3

Phone 1 on a Windows 11 PC, SSH over the USB network link, with the `tpu1` kernel (patch 1 and not patch 2):

| Copy | USB 2 | USB 3 |
|---|---|---|
| PC to phone, one at a time | 35 MB/s | 131-134 MB/s |
| Phone to PC, one at a time | 42 MB/s | 135-142 MB/s |
| PC to phone, four at once | not measured | about 200 MB/s |
| Both ways, two each | not measured | about 135 + 113 MB/s |

No stall in 4 GB of single copies or in about 70 seconds of parallel ones. SSH encryption is probably part of the limit.

With patch 1 only one cable orientation gives USB 3. In the other, the phone falls back to USB 2 and Windows also lists an "Unknown USB Device (Port Reset Failed)". Flip the plug at the phone.

### Better: the USB fix from #376

Both phones now run [#376](https://github.com/omamobile/linux-omamobile/pull/376) at `02d5a2251` on top of #349, in place of patch 1. All tests passed at 10 Gbps, and phone to PC went from about 220 to about 375 MB/s. It needs `tcpci_maxim` and `gpio_max77759`. On an older device package, allow them with a file `/etc/modprobe.d/omamobile-max77759.conf` that holds only `blacklist nvmem_max77759`. Without them the link is USB 2. Phone 2 can no longer connect at 5 Gbps on this kernel, and phone 1 never could. Use 10 Gbps ports and cables.

### Sleep

Phone 2 slept 6 times for 30 seconds on the `tpu1` kernel, with the modem off. It woke up every time and the TPU test passed after each one.

### Phone 2 stalls at 10 Gbps

**Update 2026-12-25: fixed with a new cable.** We used a new USB-A to USB-C 3.1 Gen 2, 10Gbps, USB-IF Certified cable. Phone 2 then moved over 40 GB at 10 Gbps with no stall, at about 210 MB/s to the phone and 221 MB/s from it. The PC port changed too, so the old port could also be the cause. Try a new cable first. The 5 Gbps service below is now off.

Do not use the 5 Gbps service on every phone. Phone 1 cannot connect at 5 Gbps at all. The log says `unexpected direction for Data Phase`. A developer sees the same thing on another phone in [#376](https://github.com/omamobile/linux-omamobile/pull/376).

What we saw with the old cable:

Same PC, port, cable and kernel as phone 1. PC-to-phone copies:

| Link speed | Result |
|---|---|
| 10 Gbps (`super-speed-plus`) | stalled 3 times out of 3, after 203 to 459 MB |
| 5 Gbps (`super-speed`) | two 20-second runs, about 3.9 GB each at about 200 MB/s, no stall |

At 5 Gbps it also ran about 131 + 128 MB/s both ways at once, and a 2.9 GB file arrived with a matching SHA-256.

During a stall the phone can still send but receives nothing. The link reports U0, the controller has receive buffers queued, and the kernel logs no error. Traffic from the phone does not revive it, which is why we doubt the bug fixed by patch 2. Reconnecting the gadget does. We do not know the root cause. Both phones report hardware revision MP1.0, but their main boards have different part numbers.

The workaround is a boot service that holds the gadget at 5 Gbps: copy [usb-gadget-5gbps](scripts/usb-gadget-5gbps) to `/usr/local/bin/` (mode 755) and [usb-gadget-5gbps.service](scripts/usb-gadget-5gbps.service) to `/etc/systemd/system/`, then `systemctl enable --now usb-gadget-5gbps`. It drops the USB link for a moment, so run it over Wi-Fi. It held across a reboot.

## Not tested

- Suspend for longer than 30 seconds.
- Long TPU runs on our phones. The author reports a 30-minute soak.

## Risk

This replaces the phone's kernel. On our phones the Android slot no longer boots, so the way back is Fastboot Mode and the saved boot images. Keep both ready before you try it.

## Licences

Kernel patches: GPL-2.0, like the kernel. Scripts and text: MIT.
