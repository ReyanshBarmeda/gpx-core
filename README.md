# gpx-core

A GPU written from scratch in SystemVerilog. PCIe edge card, dedicated VRAM,
HDMI out.

The RTL has no comments. That is a rule, not an oversight, and CI fails the
build if one shows up.

## checks

    python -m pip install -r tb/cocotb/requirements.txt
    bash ci/lint.sh
    bash ci/sim.sh
    bash ci/formal.sh
    bash ci/host.sh
