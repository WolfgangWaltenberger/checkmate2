#!/usr/bin/env bash
set -euo pipefail

# ---------------------------------------------------------------------------
# Include-layout shim: CheckMATE sources include "external/ExRootAnalysis/...
# and "external/fastjet/..., which a standard Delphes tree keeps under
# external/, but conda-forge flattens into $PREFIX/include. Symlink shim:
mkdir -p compat/external
ln -sfn "$PREFIX/include/ExRootAnalysis" compat/external/ExRootAnalysis
ln -sfn "$PREFIX/include/fastjet"        compat/external/fastjet

autoreconf -i

# ROOT 6.40 is configured with C++20; CheckMATE's configure.ac only requests
# C++11. Match ROOT's standard to avoid the -Wcpp mismatch warning.
export CXXFLAGS="${CXXFLAGS:-} -std=gnu++20"

./configure --prefix="$PREFIX" \
    --with-delphes="$PREFIX/include" \
    --with-pythia="$PREFIX" \
    --with-hepmc="$PREFIX" \
    CPPFLAGS="-I$SRC_DIR/compat" \
    LDFLAGS="-L$PREFIX/lib -Wl,-rpath,$PREFIX/lib"

make -j"${CPU_COUNT}"

# install-data-hook runs download.sh, which fetches per-analysis auxiliary
# data (BDT weights, HEPData likelihoods, ONNX models) from the internet.
# Keep the package lean and the build offline: neutralize the hook.
printf '#!/bin/sh\nexit 0\n' > download.sh

make install
