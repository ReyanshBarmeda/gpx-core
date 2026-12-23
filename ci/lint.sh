#!/usr/bin/env bash
# Checks register/packet map parity between RTL and host headers and lints
# every RTL module with Verilator.
set -uo pipefail

status=0

if ! python3 ci/regmap.py; then
  echo "register map drift"
  status=1
fi

if ! python3 ci/pktmap.py; then
  echo "packet map drift"
  status=1
fi

for f in $(find rtl -name '*.sv' | sort); do
  top=$(basename "${f}" .sv)
  if [ "${top}" = "gpu_pkg" ]; then
    continue
  fi
  if ! verilator --lint-only -Wall -Wno-UNUSEDPARAM --top-module "${top}" $(find rtl -name '*.sv' | sort); then
    echo "lint failed: ${f}"
    status=1
  fi
done

exit $status
