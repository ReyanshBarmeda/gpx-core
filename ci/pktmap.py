# Checks packet opcodes, packet word counts, and shared GPU constants
# between gpu_pkg.sv and gpu_regs.h.

import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parent.parent
sv = (root / "rtl" / "common" / "gpu_pkg.sv").read_text()
hdr = (root / "host" / "libgpu1" / "gpu_regs.h").read_text()

sv_ops = {
    "GPU_PKT_" + name: int(val, 16)
    for name, val in re.findall(
        r"localparam logic \[7:0\] PKT_([A-Z0-9_]+)\s*=\s*8'h([0-9A-Fa-f]+);", sv
    )
}
h_ops = {
    name: int(val, 16)
    for name, val in re.findall(r"#define (GPU_PKT_[A-Z0-9_]+)\s+0x([0-9A-Fa-f]+)u", hdr)
}

sv_words = {
    "GPU_PKT_" + name + "_WORDS": int(val)
    for name, val in re.findall(
        r"localparam int unsigned PKT_([A-Z0-9_]+)_WORDS\s*=\s*([0-9]+);", sv
    )
}
h_words = {
    name: int(val)
    for name, val in re.findall(r"#define (GPU_PKT_[A-Z0-9_]+_WORDS)\s+([0-9]+)u", hdr)
}

fail = False

for name in sorted(set(sv_ops) | set(h_ops)):
    a = sv_ops.get(name)
    b = h_ops.get(name)
    if a != b:
        print(f"opcode mismatch {name}: rtl={a} host={b}")
        fail = True

for name in sorted(set(sv_words) | set(h_words)):
    a = sv_words.get(name)
    b = h_words.get(name)
    if a != b:
        print(f"word count mismatch {name}: rtl={a} host={b}")
        fail = True

sv_consts = {}
for name, hx, dec in re.findall(
    r"localparam logic \[[0-9]+:0\] (GPU_[A-Z0-9_]+)\s*=\s*[0-9]+'(?:h([0-9A-Fa-f_]+)|d([0-9_]+));", sv
):
    if name.startswith("GPU_PKT_") or name.startswith("GPU_CSR_") or name == "GPU_ID":
        continue
    sv_consts[name] = int(hx.replace("_", ""), 16) if hx else int(dec, 10)
h_consts = {}
for name, val in re.findall(r"#define (GPU_[A-Z0-9_]+)\s+(0x[0-9A-Fa-f]+|\d+)u", hdr):
    if name.startswith("GPU_PKT_") or name.startswith("GPU_CSR_") or name == "GPU_ID":
        continue
    h_consts[name] = int(val, 0)

for name in sorted(set(sv_consts) | set(h_consts)):
    a = sv_consts.get(name)
    b = h_consts.get(name)
    if a != b:
        print(f"state map mismatch {name}: rtl={a} host={b}")
        fail = True

if not sv_consts:
    print("no state constants found in rtl")
    fail = True

if not sv_ops:
    print("no packet opcodes found in rtl")
    fail = True

if fail:
    sys.exit(1)
