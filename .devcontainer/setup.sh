#!/usr/bin/env bash
set -euo pipefail

sudo apt-get update
sudo apt-get install -y --no-install-recommends build-essential curl git gtkwave libx11-dev

python -m pip install --upgrade pip
python -m pip install -r tb/cocotb/requirements.txt

url=$(curl -fsSL https://api.github.com/repos/YosysHQ/oss-cad-suite-build/releases/latest \
  | grep -o 'https://[^"]*oss-cad-suite-linux-x64-[0-9]*\.tgz' \
  | head -n 1)

if [ -n "${url}" ]; then
  curl -fsSL "${url}" -o /tmp/oss-cad-suite.tgz
  sudo tar -xzf /tmp/oss-cad-suite.tgz -C /opt
  echo 'source /opt/oss-cad-suite/environment' >> "$HOME/.bashrc"
else
  sudo apt-get install -y verilator yosys
fi
