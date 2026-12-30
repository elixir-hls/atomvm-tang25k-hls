# Common environment for the scripts of ehls_tang25k_riscv (sourced): elixir-hls (the
# compiler) builds the circuits, this repository puts them into the SoC and AtomVM. The
# scripts run in an application's directory (APP_DIR, default: the current directory): its
# Elixir / Erlang sources are in APP_DIR/lib, everything built goes to APP_DIR/build.
#
# An application that is a Mix project names this repository and its block packages as
# dependencies (mix.exs; mix deps.get): elixir-hls, atomvm-tang25k and the packages are then
# found where Mix put them (`mix ehls.deps`). Otherwise ELIXIR_HLS / ATOMVM_TANG25K, else next to
# this directory. APP_DIR/hls.env (optional, sourced) names the block packages the application
# uses, by dependency name or by directory (relative to APP_DIR), and may pick Gowin's place /
# route options:
#   EHLS_BLOCKS=ehls_usb_host:ehls_blocks      # ':'-separated
#   EHLS_BLOCKS=..:../../ehls_usb_host                 # directories
#   GW_PLACE=1
#   GW_SDP36=1                                                   # 32/36-bit block RAMs kept whole
_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$(cd "${APP_DIR:-$PWD}" && pwd)"
if [ -f "$APP_DIR/hls.env" ]; then
    source "$APP_DIR/hls.env"
fi
# absolute: Mix takes a path in a dependency's mix.exs from that dependency's directory
if [ -n "${ELIXIR_HLS:-}" ]; then ELIXIR_HLS="$(cd "$ELIXIR_HLS" && pwd)"; export ELIXIR_HLS; fi
# the application's Mix dependencies: "name directory" lines
EHLS_DEPS=""
if [ -f "$APP_DIR/mix.exs" ]; then
    # (without the backends: a package the application compiled without them is not compiled again for this list, where
    # it does not see the runtime, a dependency of the target's)
    EHLS_DEPS="$(cd "$APP_DIR" && env -u EHLS_DEVICE -u EHLS_SOC -u EHLS_RUNTIME mix ehls.deps 2> /dev/null | grep -E '^[a-z0-9_]+ /')" || {
        echo "env.sh: no dependencies from mix ehls.deps in $APP_DIR (run mix deps.get there)" >&2; exit 1; }
fi
hls_dep() { echo "$EHLS_DEPS" | awk -v n="$1" '$1 == n { print $2 }'; }
# Gowin placement / routing algorithms (gateware/soc.py), from the environment or hls.env
if [ -n "${GW_PLACE:-}" ]; then export GW_PLACE; fi
if [ -n "${GW_ROUTE:-}" ]; then export GW_ROUTE; fi
if [ -n "${GW_SDP36:-}" ]; then export GW_SDP36; fi
# timing waivers (check_timing.py, run by build_soc.sh), from the environment or hls.env
if [ -n "${EHLS_TIMING_WAIVE:-}" ]; then export EHLS_TIMING_WAIVE; fi
if [ -n "${EHLS_MARGIN_WAIVE:-}" ]; then export EHLS_MARGIN_WAIVE; fi
# block packages (EHLS.Blocks): absolute roots, for gateware/soc.py too
_pkgs=()
for _p in ${EHLS_BLOCKS:+${EHLS_BLOCKS//:/ }}; do
    case "$_p" in
    /*) ;;
    .*|*/*) _p="$APP_DIR/$_p" ;;
    *) _d="$(hls_dep "$_p")"
       [ -n "$_d" ] || { echo "env.sh: block package $_p is not a dependency of $APP_DIR (mix.exs)" >&2; exit 1; }
       _p="$_d" ;;
    esac
    [ -d "$_p" ] || { echo "env.sh: block package $_p not found (EHLS_BLOCKS)" >&2; exit 1; }
    _pkgs+=("$(cd "$_p" && pwd)")
done
PKG_DIRS=("${_pkgs[@]+"${_pkgs[@]}"}")
EHLS_BLOCKS="$(IFS=:; echo "${PKG_DIRS[*]}")"
export EHLS_BLOCKS
# The base: LiteX SoC + AtomVM for the Tang Primer 25K (atomvm-tang25k)
_d="$(hls_dep atomvm_tang25k)"
BASE="${ATOMVM_TANG25K:-${_d:-$_HERE/../atomvm-tang25k}}"
export ATOMVM_TANG25K="$BASE"
# The application's SoC and AtomVM build replace the base ones (read by the base scripts)
export SOC_DIR="${SOC_DIR:-$APP_DIR/build/soc}"
export ATOMVM_BUILD_DIR="${ATOMVM_BUILD_DIR:-$APP_DIR/build/app_atomvm}"
source "$BASE/scripts/env.sh"           # BITSTREAM, CSR_JSON, HOST_DIR, UART_PORT, ...
ROOT="$_HERE"                            # this framework (the base env.sh set ROOT to the base)
OUT="$APP_DIR/build"
export OUT
# CIRCT_BIN (the CIRCT release binaries' directory) comes from the environment: elixir-hls'
# mix ehls.compile requires it
# elixir-hls and the backends of this target: the Gowin GW5A device, the LiteX SoC, the
# AtomVM runtime (their files in elixir-hls priv/backend/<name> and ehls_atomvm priv)
_d="$(hls_dep elixir_hls)"
_given="${ELIXIR_HLS:-}"
ELIXIR_HLS="$(cd "${ELIXIR_HLS:-${_d:-$_HERE/../elixir-hls}}" && pwd)"
export ELIXIR_HLS
# the AtomVM runtime (ehls_atomvm: a package of its own in elixir-hls' repository): EHLS_ATOMVM, else the one of the
# elixir-hls given, else the application's dependency
_d="$(hls_dep ehls_atomvm)"
if [ -n "$_given" ] && [ -d "$ELIXIR_HLS/ehls_atomvm" ]; then _d="$ELIXIR_HLS/ehls_atomvm"; fi
EHLS_ATOMVM_PKG="$(cd "${EHLS_ATOMVM:-${_d:-$ELIXIR_HLS/ehls_atomvm}}" && pwd)"
# (EHLS.Tang25K.RISCV.Target gives the same, or what the application's config names)
export EHLS_DEVICE="${EHLS_DEVICE:-gowin_gw5a}" EHLS_SOC="${EHLS_SOC:-litex}" EHLS_RUNTIME="${EHLS_RUNTIME:-EHLS.Runtime.AtomVM}"
# the board's parts for EHLS.GPIO (use EHLS, blocks: [{EHLS.GPIO, board: [:led0, ...]}])
export EHLS_BOARD_GPIO="$_HERE/board_gpio.json"
EHLS_GOWIN="$ELIXIR_HLS/priv/backend/gowin"
EHLS_ATOMVM_PRIV="$EHLS_ATOMVM_PKG/priv"
# mix in the runtime's package, whose one dependency is that elixir-hls (ELIXIR_HLS): both are compiled there, for an
# application that is no Mix project too. With its own mix.exs (not the application's MIX_EXS, if one is set), in prod
ehls_mix() { (cd "$EHLS_ATOMVM_PKG" && env -u MIX_EXS -u MIX_TARGET MIX_ENV=prod mix "$@"); }
hls_ebin() {
    ehls_mix compile > /dev/null 2>&1 || { echo "elixir-hls: mix compile failed" >&2; exit 1; }
    EHLS_EBIN="$EHLS_ATOMVM_PKG/_build/prod/lib/elixir_hls/ebin"
    EHLS_ATOMVM_EBIN="$EHLS_ATOMVM_PKG/_build/prod/lib/ehls_atomvm/ebin"   # the runtime backend, named by EHLS_RUNTIME
}

# files of the AtomVM runtime backend, this target, the block packages and the application:
# hls_files <subdir> <glob>. The application's are those of <subdir> and its subdirectories (lib/my_app/*.ex, as
# Mix compiles them); the others' only those of <subdir> itself (their subdirectories hold host-side code: Mix tasks).
hls_files() {
    local d f
    local dirs=("$EHLS_ATOMVM_PRIV" "$ROOT" "${PKG_DIRS[@]+"${PKG_DIRS[@]}"}")
    for d in "${dirs[@]}"; do
        for f in "$d/$1"/$2; do
            [ -e "$f" ] && echo "$f"
        done
    done
    if [ "$APP_DIR" != "$ROOT" ] && [ -d "$APP_DIR/$1" ]; then
        find "$APP_DIR/$1" -type f -name "$2" | LC_ALL=C sort
    fi
    return 0
}

# The AtomVM image fits its flash slot: vm at 0x100000, the library pack at 0x200000 (the base's
# scripts/flash.sh), so 1 MiB with the 8-byte header ([length][CRC32]). A larger image written there
# overwrites the start of the library pack, and the board stops at the application's first library module.
VM_SLOT=$((0x100000))
VM_HEADER=8
require_vm_fits() {   # require_vm_fits <AtomVM.bin>
    local size limit
    size=$(stat -c %s "$1")
    limit=$((VM_SLOT - VM_HEADER))
    [ "$size" -le "$limit" ] && return 0
    echo "$1: $size bytes, over the $limit bytes the vm slot holds (flash 0x100000-0x200000 with its" >&2
    echo "$VM_HEADER-byte header) by $((size - limit)); written there it would overwrite the library pack at 0x200000." >&2
    exit 1
}

# A SoC is used (run.sh, flash.sh bitstream) only when it met its timing (TIMING_OK from
# the Gowin backend's check_timing.py, run by build_soc.sh) or with EHLS_ACCEPT_TIMING=1 for this once.
require_timing_ok() {
    [ -e "$SOC_DIR/TIMING_OK" ] && return 0
    if [ "${EHLS_ACCEPT_TIMING:-0}" = 1 ]; then
        echo "WARNING: $SOC_DIR has not passed the timing check; used because EHLS_ACCEPT_TIMING=1" >&2
        return 0
    fi
    echo "$SOC_DIR has not passed the timing check ($EHLS_GOWIN/check_timing.py $SOC_DIR shows why)." >&2
    echo "Accept it in hls.env (EHLS_TIMING_WAIVE / EHLS_MARGIN_WAIVE) and run check_timing.py," >&2
    echo "or use it this once with EHLS_ACCEPT_TIMING=1." >&2
    exit 1
}
