#!/usr/bin/env python3
# R33b — context dumps: MANUAL_CMD injection sites + MEM shuttle sequence (blob_12/golden/v0.4)
import sys
sys.path.insert(0, "/home/qvy/Code/meson-vdec-hevc/scripts")
from mc_r15_parsercmd import load, dis, IMAGES

SITES = {  # name: (manual-region center, mem-shuttle center)
    "golden":  ((0x2a0, 0x2c4), (0x3f5, 0x420)),
    "blob_12": ((0x293, 0x2b7), (0x3e9, 0x414)),
    "v0.4":    ((0x2d8, 0x2fc), (0x440, 0x464)),
}
for nm, ((a1, a2), (b1, b2)) in SITES.items():
    words = load(IMAGES[nm][0] if isinstance(IMAGES[nm], tuple) else IMAGES[nm])
    print(f"===== {nm}: MANUAL_CMD region 0x{a1:x}-0x{a2:x} =====")
    for i in range(a1, a2 + 1):
        print(f"  0x{i:04x}: {dis(words, i)}")
    print(f"===== {nm}: MEM shuttle region 0x{b1:x}-0x{b2:x} =====")
    for i in range(b1, b2 + 1):
        print(f"  0x{i:04x}: {dis(words, i)}")
    print()
