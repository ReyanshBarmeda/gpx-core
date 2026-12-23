#!/usr/bin/env bash
set -uo pipefail

status=0

if grep -RnE '//|/\*' rtl tb --include='*.sv' --include='*.v'; then
  echo "comment found in rtl"
  status=1
fi

if grep -RnE '^[[:space:]]*#' rtl tb ci host tt --include='*.py' 2>/dev/null | grep -v ':#!'; then
  echo "comment found in python"
  status=1
fi

if grep -RnE '//|/\*' host --include='*.h' --include='*.c' 2>/dev/null; then
  echo "comment found in host"
  status=1
fi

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
