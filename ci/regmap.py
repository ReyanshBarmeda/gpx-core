# Checks CSR offsets and GPU_ID match between gpu_pkg.sv and gpu_regs.h.

import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parent.parent
sv = (root / "rtl" / "common" / "gpu_pkg.sv").read_text()
hdr = (root / "host" / "libgpu1" / "gpu_regs.h").read_text()

sv_regs = {}
for name, val in re.findall(
    r"localparam logic \[11:0\] (CSR_[A-Z0-9_]+)\s*=\s*12'h([0-9A-Fa-f]+);", sv
):
    sv_regs["GPU_" + name] = int(val, 16)

h_regs = {}
for name, val in re.findall(r"#define (GPU_CSR_[A-Z0-9_]+)\s+0x([0-9A-Fa-f]+)u", hdr):
    h_regs[name] = int(val, 16)

fail = False

for name in sorted(set(sv_regs) | set(h_regs)):
    a = sv_regs.get(name)
    b = h_regs.get(name)
    if a != b:
        print(f"register mismatch {name}: rtl={a} host={b}")
        fail = True

m = re.search(r"localparam logic \[31:0\] GPU_ID = 32'h([0-9A-Fa-f_]+);", sv)
g = re.search(r"#define GPU_ID 0x([0-9A-Fa-f]+)u", hdr)
if not m or not g:
    print("gpu id not found")
    fail = True
elif int(m.group(1).replace("_", ""), 16) != int(g.group(1), 16):
    print("gpu id mismatch")
    fail = True

if fail:
    sys.exit(1)
