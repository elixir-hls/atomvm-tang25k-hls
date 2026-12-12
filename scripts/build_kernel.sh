#!/usr/bin/env bash
# Compile the application's defhls functions and pipelines with elixir-hls (mix ehls.compile:
# CIRCT, each kernel checked in simulation against Elixir) into build/hw (kernels.json,
# pipelines.json, ... for gateware/soc.py) and build/gen/hw_kernels.erl (the AtomVM runtime
# backend). Compiled along: the backend's lib/*.ex (EHLS.Check) and the block packages'
# lib/*.ex. Then the same functions as C for the CPU (mix ehls.compile --target cpu, each checked
# against Elixir with the host's gcc): build/gen/ehls_nif_kernels.c, which build_atomvm.sh builds
# into AtomVM (the hwnif NIFs), and build/gen/hw_nif.erl; used by a stage `on: :cpu`, by
# instances on the CPU with EHLS_CPU=nif and by modules placed as C (`use EHLS, on: :nif`, or
# `on: :cpu` with EHLS_CPU=nif), whose C goes into the same file.
# usage (in the application's directory): [N=2000] scripts/build_kernel.sh <file.ex>...
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
[ $# -gt 0 ] || { sed -n 2,6p "$0"; exit 1; }
WITH=()
for f in $(hls_files lib '*.ex'); do
    case "$f" in "$APP_DIR"/lib/*) ;; *) WITH+=(--with "$f") ;; esac  # the application's own files are FILES
done
FILES=()
for f in "$@"; do FILES+=("$(realpath "$f")"); done
# the C's slice: NIF_SLICE_MS (config :elixir_hls, nif_slice_ms:), else elixir-hls' default; the circuits' build takes it
# too (a loop instance's C on the CPU)
SLICE=()
if [ -n "${NIF_SLICE_MS:-}" ]; then SLICE=(--nif-slice-ms "$NIF_SLICE_MS"); fi
ehls_mix ehls.compile --out "$OUT" "${SLICE[@]+"${SLICE[@]}"}" "${WITH[@]}" "${FILES[@]}"
# (an application without a defhls function or a module placed as C has nothing to make C of)
native='on: :nif'
if [ "${EHLS_CPU:-}" = nif ]; then native='on: :(nif|cpu)'; fi
if python3 -c 'import json, sys; sys.exit(0 if json.load(open(sys.argv[1])) else 1)' "$OUT/hw/kernels.json" ||
   grep -qE "use EHLS,.*$native" "${FILES[@]}" $(hls_files lib '*.ex'); then  # the packages' modules too
    ehls_mix ehls.compile --target cpu --out "$OUT" "${SLICE[@]+"${SLICE[@]}"}" "${WITH[@]}" "${FILES[@]}"
fi
