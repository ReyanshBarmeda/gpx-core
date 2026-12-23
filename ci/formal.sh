#!/usr/bin/env bash
# Runs the SymbiYosys proofs for the basic common blocks.
set -euo pipefail

for f in fifo_sync round_robin_arb skid_buffer axi_lite_slave; do
  sby -f "${f}.sby"
done
