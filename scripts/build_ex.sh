#!/usr/bin/env bash
# Compile the application (APP_DIR/lib: all .ex / .erl) with the AtomVM runtime backend's
# lib/ (ehls_atomvm: the hwstream NIF stubs, EHLS.Check), the block packages' lib/ (NIF stubs,
# EHLS.Blocks modules), elixir-hls' module HLS and build/gen/hw_kernels.erl into the
# application pack build/<name>.avm starting <Module>.start/0, precompiled for riscv32 unless
# EMU=1.
# usage (in the application's directory): [EMU=1] scripts/build_ex.sh <name> <Module>
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
NAME="${1:?usage: $0 <name> <Module>}"
MOD="Elixir.${2:?usage: $0 <name> <Module>}"
B="$OUT/$NAME"
rm -rf "$B" && mkdir -p "$B/riscv32"
hls_ebin
erlc -o "$B" $(hls_files lib '*.erl') $(ls "$OUT"/gen/*.erl 2>/dev/null)   # + hw_kernels (build_kernel.sh)
elixirc -pa "$EHLS_EBIN" -pa "$EHLS_ATOMVM_EBIN" -pa "$B" -o "$B" $(hls_files lib '*.ex') > /dev/null
# from elixir-hls only EHLS (the generated code's helpers: wrap, state, run_cpu), EHLS.GPIO,
# EHLS.CpuInstance (an instance placed on the CPU), EHLS.Server (a process owning an instance), EHLS.PubSub (a process
# receiving a topic's events), and below what only some applications use; the compiler (EHLS.MLIR,
# EHLS.Pipeline, EHLS.Blocks, the Mix task) runs on the host. EHLS.NIF.Module (the call of a module's C, use EHLS,
# on: :nif) only when elixir-hls has it
cp "$EHLS_EBIN/Elixir.EHLS.beam" "$EHLS_EBIN/Elixir.EHLS.GPIO.beam" "$EHLS_EBIN/Elixir.EHLS.CpuInstance.beam" \
   "$EHLS_EBIN/Elixir.EHLS.Server.beam" "$EHLS_EBIN/Elixir.EHLS.PubSub.beam" "$B/"
if [ -f "$EHLS_EBIN/Elixir.EHLS.NIF.Module.beam" ]; then cp "$EHLS_EBIN/Elixir.EHLS.NIF.Module.beam" "$B/"; fi
# only where the application reaches them: EHLS.Agent (an agent's state read by its name), EHLS.Memory (a block package's memory
# from the CPU) and Elixir's Agent, which AtomVM has not: the machine's own Agent, its server from scripts/agent_server.ex
OPTIONAL="Elixir.EHLS.Agent Elixir.EHLS.Memory Elixir.EHLS.MemoryPlace Elixir.Agent Elixir.Agent.Server"
cp "$EHLS_EBIN/Elixir.EHLS.Agent.beam" "$EHLS_EBIN/Elixir.EHLS.Memory.beam" "$EHLS_EBIN/Elixir.EHLS.MemoryPlace.beam" "$B/"
if [ ! -f "$B/Elixir.Agent.beam" ]; then
    cp "$(elixir -e 'IO.write(:code.which(Agent))')" "$B/"
    elixirc --ignore-module-conflict -o "$B" "$(dirname "${BASH_SOURCE[0]}")/agent_server.ex" > /dev/null
fi
# of the block packages' Elixir modules only those the application reaches (scripts/avm_reach.erl): their circuits'
# CPU code (the instances are in the FPGA) and their EHLS.Blocks descriptions (the build's, on the host) stay out;
# AVM_KEEP="Elixir.A Elixir.B" keeps modules the application reaches only by a name it builds at run time
mkdir -p "$B/left_out"
erlc -o "$B/left_out" "$(dirname "${BASH_SOURCE[0]}")/avm_reach.erl"
PKG_SRC=()
for d in "${PKG_DIRS[@]+"${PKG_DIRS[@]}"}"; do
    for f in "$d"/lib/*.ex; do [ -e "$f" ] && PKG_SRC+=("$(realpath -s "$f")"); done
done
LEFT_OUT=$(erl -noshell -pa "$B/left_out" -run avm_reach main "$B" "$MOD" "${AVM_KEEP:-}" "$OPTIONAL" "${PKG_SRC[@]+"${PKG_SRC[@]}"}")
for m in $LEFT_OUT; do mv "$B/$m.beam" "$B/left_out/"; done
[ -z "$LEFT_OUT" ] || echo "build_ex.sh: left out, not reached by the application: $(echo $LEFT_OUT | sed 's/Elixir\.//g')"
BEAMS=("$B"/*.beam)
if [ "${EMU:-0}" != 1 ]; then
    erl -pa "$HOST_DIR/libs/jit/src/beams" -noshell -s jit_precompile -s init stop \
        -- riscv32 "$B/riscv32/" "${BEAMS[@]}"
    BEAMS=("$B"/riscv32/*.beam)
fi
"$HOST_DIR/tools/packbeam/packbeam" create -s "$MOD" "$OUT/$NAME.avm" "${BEAMS[@]}"
ls -l "$OUT/$NAME.avm"
# the board's slot for an application (the base's AtomVM, CONFIG_AVM_APP_SIZE): a larger pack is cut short by the
# loader, and AtomVM runs whatever application the flash held before
SLOT=$(sed -n 's/^CONFIG_AVM_APP_SIZE=//p' "$BASE/apps/atomvm/prj.conf")
SIZE=$(stat -c %s "$OUT/$NAME.avm")
if [ -n "$SLOT" ] && [ "$SIZE" -gt $((SLOT)) ]; then
    echo "build_ex.sh: $NAME.avm is $SIZE bytes, more than the board's application slot ($((SLOT)) bytes)" >&2
    exit 1
fi
