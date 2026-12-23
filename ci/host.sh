#!/usr/bin/env bash
set -euo pipefail

cd host
make test
make build/libGL.so.1
make scene
