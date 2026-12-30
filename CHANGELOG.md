# Changelog

## 0.4.0 (2026-12-30)

Needs elixir_hls 0.4 and ehls_atomvm 0.4.

- **Renamed:** the package `atomvm_tang25k_hls` is `ehls_tang25k_riscv`, its target `:tang25k_riscv`
  (`EHLS.Tang25K.RISCV.Target`): `config :elixir_hls, target: :tang25k_riscv`.
- The AtomVM runtime comes from its own package, `ehls_atomvm`, a dependency of this one: an application changes nothing.
  With the scripts by hand it is found in the elixir-hls of `ELIXIR_HLS`, or at `EHLS_ATOMVM`.
- The target names its backends (`EHLS.Target.backends/0`), so an application's `mix` for the board needs none in its config.
- The examples and the virtual panel's circuits are `def` with `@spec` (elixir-hls has no `defhls` any more); where a value
  is cut to its type, the cut is written. An instance with arguments has its types in a `@spec` too.
- The functions of `transform` give a list, `{[y], next}`, as `Stream.transform/3`'s (elixir-hls 0.4); the circuits are as before.
- The virtual panel: `xs |> virtual_leds_out()`, and the LEDs lit before the first word are the package's option `initial:` (0, none), where
  they were the argument, `virtual_leds_out(1)`.
- The HID and virtual panel packages say only what differs from the defaults of `use EHLS.Blocks`.
- `EHLS.Memory.of(package, name)`, a block package's memory from the CPU, and Elixir's `Agent`, which holds it: in the application's
  pack where the application uses them, as `EHLS.Agent`. (AtomVM has no `Agent`: its process is `scripts/agent_server.ex`.)
- `scripts/env.sh`: `mix ehls.deps` runs without the board's device and runtime in the environment; with them elixir-hls
  compiled the packages again for the board, without ehls_atomvm, and stopped.

## 0.3.0 (2026-12-21)

Needs elixir_hls 0.3.0; with the USB host, atomvm_tang25k_usb_host 0.4.0.

- `config :elixir_hls, nif_slice_ms:` removed, with elixir-hls' build-wide slice (elixir-hls-dev#241): a module placed
  as C declares its own, `use EHLS, on: :nif, slice_ms: n` (#67).
- `EHLS.CpuLoop` no longer packed: loop instances are gone from elixir-hls (elixir-hls-dev#241); usb-host 0.4.0 no
  longer has one (#67).
- An AtomVM image over its flash slot (1 MiB at 0x100000, with the 8-byte header) stops build_atomvm.sh and
  flash.sh with its size and the limit, instead of being written over the start of the library pack (#69).
- The application's pack holds only the block packages' modules the application reaches (calls, module names in
  its atoms and literals; `AVM_KEEP` for names built at run time): the circuits' CPU code and the `EHLS.Blocks`
  descriptions stay out. The FM radio's pack is 1.25 MB instead of 2.29 MB, which was over the 2 MiB slot with
  usb-host 0.4.0's soft PHY (#74).

## 0.2.0 (2026-12-15)

Needs elixir_hls 0.2.

- Packs the C of modules placed with `use EHLS, on: :nif` (`EHLS.NIF.Module`) and of loop instances (`EHLS.CpuLoop`)
  with the application (#56, #58); `config :elixir_hls, nif_slice_ms:` goes to their build (#59).
- The SoC passes the Gowin device backend to `add_hls` (`device=gowin_litex`), so a package's Verilog modules get
  their pads' constraints too (#63).
- `gowin: [sdp36: true]`: 32/36-bit block RAMs kept whole (#48).
- The virtual LED panel (blocks/virtual-panel/): a configurable panel of LEDs, labelled parts and GPIO wiring on the
  3.5-inch LCD, built in Elixir HLS, its art as a table in block RAM (#45, #46, #54); examples `virtual_led_demo.ex`,
  `virtual_parts_demo.ex`.
- The Dock's USB HID keyboard (blocks/hid/, #44).
- FMBench (`examples/lib/fm_bench.ex`): the FM radio's demodulator on fixed data, compared with expected outputs (#43).
- `mix ehls.run`: the app from the SPI flash, until Ctrl+C (#39); env.sh takes the application's lib/ subdirectories
  and exports hls.env's timing waivers (#52); build_atomvm.sh takes a build/app_atomvm made elsewhere (#37).

## 0.1.0 (2026-11-20)

The first release.
