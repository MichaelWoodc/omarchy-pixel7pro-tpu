#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Load the GPU with an ncnn Vulkan model and check every answer.

  gpu-load.py SECONDS MODEL.param MODEL.bin IMAGE

Run three at once to keep the Mali-G710 busy. Needs ncnn, numpy and Pillow.
The model used for the README's numbers is PP-OCRv5 mobile detection.
"""
import sys
import time

import ncnn
import numpy as np
from PIL import Image

seconds, param, weights, image = float(sys.argv[1]), *sys.argv[2:5]
net = ncnn.Net()
net.opt.use_vulkan_compute = True
net.opt.num_threads = 1
assert net.load_param(param) == 0 and net.load_model(weights) == 0
picture = np.asarray(Image.open(image).convert("RGB").resize((1280, 960)), np.float32)
data = np.ascontiguousarray(((picture / 255 - 0.5) / 0.5).transpose(2, 0, 1))
first, runs, wrong, start = None, 0, 0, time.time()
while time.time() - start < seconds:
    ex = net.create_extractor()
    ex.input("in0", ncnn.Mat(data))
    out = np.array(ex.extract("out0")[1])
    if first is None:
        first = out
    elif not np.isfinite(out).all() or np.abs(out - first).max() > 0.02:
        wrong += 1
    runs += 1
print(f"{runs} runs, {runs / (time.time() - start):.2f}/s, {wrong} wrong")
