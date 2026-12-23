#!/usr/bin/env bash
# Builds and runs the host shim tests, libGL, and the scene generator.
set -euo pipefail

cd host
make test
make build/libGL.so.1
make scene
