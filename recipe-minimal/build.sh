#!/usr/bin/env bash
set -euo pipefail

# Minimal variant build (recipe-minimal/): identical to recipe/build.sh
# except that Pythia 8 is NOT installed in the host env, so configure runs
# without --with-pythia and the build compiles with HAVE_PYTHIA off (the
# PythiaHandler sources are excluded by tools/fritz/Makefile.am).
# Delphes is still required and configured as in the full recipe.

# ---------------------------------------------------------------------------
# conda-build's `path:` source copies untracked files as-is, and this repo
# carries a full in-tree build plus downloaded analysis data. Remove them so
# the package builds from clean sources (mirrors .gitignore):
find . -name "*.o" -delete
find . -name "*.lo" -delete
find . -name "*.la" -delete
find . -name "*.dirstamp" -delete
find . -depth -type d \( -name ".deps" -o -name ".libs" -o -name "__pycache__" \) -exec rm -rf {} +
rm -f py.py download.sh libtool stamp-h1 config.log config.status
rm -rf autom4te.cache compat tools/fritz/bin tools/analysis/lib
# the local conda channel (gitignored) must not leak into the shipped source
rm -rf conda-dist
rm -f Makefile Makefile.in aclocal.m4 configure config.h
rm -f bin/CheckMATE bin/AnalysisManager bin/13tev_test.in bin/13tev_testfull2.in
rm -f data/cards/mg5_default_me5_configuration.txt
# analysis data fetched by download.sh (tracked Likelihoods JSONs are kept)
rm -rf data/atlas_2106_09609 data/atlas_2209_13935
find data -name "*.tar.gz" -delete
find data -name "*.tgz" -delete
find data -type d -name BDTxml -exec rm -rf {} +
find data -type d -name Likelihoods -not -path "*atlas_2102_10874*" -exec rm -rf {} +
rm -f data/atlas_2102_10874/Likelihoods/bOnlyFit_postFit.root

# ---------------------------------------------------------------------------
# Keep a pristine copy of the clean source: CheckMATE compiles user analyses
# at runtime against tools/analysis (info.py resolves paths['analysis'] from
# config_paths['source']), so the installed package must ship the sources.
cp -a "$SRC_DIR" "$SRC_DIR.pristine"

# ---------------------------------------------------------------------------
# Include-layout shim: CheckMATE sources include "external/ExRootAnalysis/...
# and "external/fastjet/..., which a standard Delphes tree keeps under
# external/, but conda-forge flattens into $PREFIX/include. Symlink shim:
mkdir -p compat/external
ln -sfn "$PREFIX/include/ExRootAnalysis" compat/external/ExRootAnalysis
ln -sfn "$PREFIX/include/fastjet"        compat/external/fastjet

autoreconf -i

# Match ROOT's configured C++ standard (RConfigure.h: ROOT__cplusplus) so the
# build does not emit the "C++ standard does not match ROOT configuration"
# warning regardless of which ROOT version the solver picks.
ROOT_CXX=$(grep -m1 -oE "ROOT__cplusplus [0-9]+" "$PREFIX/include/RConfigure.h" 2>/dev/null | awk '{print $2}')
case "${ROOT_CXX:-}" in
    202302L) STD=gnu++23 ;;
    202002L) STD=gnu++20 ;;
    201703L) STD=gnu++17 ;;
    *)       STD=gnu++20 ;;
esac
export CXXFLAGS="${CXXFLAGS:-} -std=${STD}"

# no --with-pythia here: the minimal build ships without Pythia 8
./configure --prefix="$PREFIX" \
    --with-delphes="$PREFIX/include" \
    --with-hepmc="$PREFIX" \
    CPPFLAGS="-I$SRC_DIR/compat" \
    LDFLAGS="-L$PREFIX/lib -Wl,-rpath,$PREFIX/lib -lfastjet"

make -j"${CPU_COUNT}"

# install-data-hook runs download.sh, which fetches per-analysis auxiliary
# data (BDT weights, HEPData likelihoods, ONNX models) from the internet.
# Keep the package lean and the build offline: neutralize the hook.
printf '#!/bin/sh\nexit 0\n' > download.sh

make install

# make install puts the nobase_*_DATA files in place with -m 644; the driver
# executes AnalysisManager, so restore the executable bit:
chmod +x "$PREFIX/share/CheckMATE/bin/AnalysisManager" 2>/dev/null || true
chmod +x "$PREFIX/bin/CheckMATE" 2>/dev/null || true

# Ship the pristine source tree and point the driver at it (conda-bld's work
# dir is ephemeral; config_paths['source'] must survive installation).
mkdir -p "$PREFIX/share/CheckMATE"
cp -a "$SRC_DIR.pristine" "$PREFIX/share/CheckMATE/source"
sed -i "s|config_paths\['source'\]='[^']*'|config_paths['source']='$PREFIX/share/CheckMATE/source'|" \
    "$PREFIX/bin/CheckMATE"
