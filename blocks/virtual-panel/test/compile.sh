# Sourced by the test runners. Compile the package as the board build does.
export ELIXIR_HLS="${EHLS_SOURCE:-${ELIXIR_HLS:-$root/../../../elixir-hls}}"

compile_panel() {
    local options="$1" frequency="$2"
    export EHLS_BLOCK_OPTIONS
    EHLS_BLOCK_OPTIONS="$(elixir -e 'IO.write(Base.encode64(:erlang.term_to_binary([{EHLS.VirtualPanel, Code.eval_string(hd(System.argv())) |> elem(0)}])))' "$options")"
    (
        cd "$ELIXIR_HLS"
        env -u MIX_EXS MIX_ENV=prod EHLS_SOC=litex EHLS_DEVICE=gowin_gw5a \
            EHLS_PANEL_SYS_CLK_HZ="$frequency" \
            mix ehls.compile --out "$work/build" --vectors 10 "$root"/lib/*.ex
    ) > "$work/compile.log" 2>&1 || { cat "$work/compile.log"; return 1; }
}
