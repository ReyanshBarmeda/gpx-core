#!/usr/bin/env bash
# Builds the synthetic scene, then runs every cocotb entry in tests.txt.
set -euo pipefail

cd tb/cocotb

make -C ../../host scene

while read -r top module src; do
  [ -z "${top}" ] && continue
  sources=""
  IFS=',' read -ra parts <<< "${src}"
  for p in "${parts[@]}"; do
    sources="${sources}${PWD}/../../${p} "
  done
  make SIM=verilator \
       TOPLEVEL="${top}" \
       MODULE="${module}" \
       VERILOG_SOURCES="${sources}" \
       SIM_BUILD="sim_build/${top}"
done < tests.txt
