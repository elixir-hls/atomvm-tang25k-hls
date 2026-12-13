# atomvm-tang25k-hls

Elixir programs on AtomVM whose FPGA circuits are written in Elixir too, on the Sipeed Tang
Primer 25K: the [elixir-hls](https://github.com/elixir-hls/elixir-hls) target for this
board. It puts the board, [atomvm-tang25k](https://github.com/elixir-hls/atomvm-tang25k)'s
LiteX SoC and AtomVM, under elixir-hls' backends (`EHLS_DEVICE=gowin_gw5a`, `EHLS_SOC=litex`,
`EHLS_RUNTIME=atomvm`) and has the scripts that build and run an application.

```elixir
defmodule KernelDemo do
  use EHLS

  defhls stream_kernel(x :: u32) :: u32 do
    a = signed(x &&& 0xFFFF, 16)
    b = signed(x >>> 16, 16)
    if a > b, do: a * 3 + b, else: a + b * 2
  end
end

KernelDemo.stream_kernel(123)    # on the CPU; in the FPGA as a stage of a definstance
```

## What the SoC gets

gateware/soc.py is atomvm-tang25k's AtomVMSoC with elixir-hls' LiteX SoC backend
(`hls_litex.add_hls`) and Gowin settings (`gowin_litex.setup`):

* Each `definstance` becomes its stages linked by registered streams, running from reset;
  an argument or a result gets a DMA engine on its own LiteDRAM port, ending in an interrupt;
  params are registers the CPU writes (`:hwstream.set_param/2`), the state of `transform` stages with a name
  is readable (`:hwstream.peek/1`).
* The kernels are wrapped in elixir-hls' stream adapters (priv/verilog).
* The LiteX backend's built-in blocks (every module gets them): `ticks(rate)` (a source of
  words at `rate` per second), `run()` (a sink doing nothing with the words, as `Stream.run`) and `hold(name)` (a sink keeping the
  latest word as a level).
* Block packages for the board's parts: `use EHLS, blocks: [...]`, found through the
  application's hls.env:
  [HID Boot Keyboard (Dock USB-A)](blocks/hid/),
  [atomvm-tang25k-usb-host](https://github.com/elixir-hls/atomvm-tang25k-usb-host),
  [atomvm-tang25k-rtlsdr](https://github.com/elixir-hls/atomvm-tang25k-rtlsdr),
  [atomvm-tang25k-i2s](https://github.com/elixir-hls/atomvm-tang25k-i2s),
  [atomvm-tang25k-rpi-display-3.5inch](https://github.com/elixir-hls/atomvm-tang25k-rpi-display-3.5inch).
  A package has `lib/*.ex` (its `EHLS.Blocks` module, `soc/0` = `:litex`), `lib/*.erl` (NIF stubs),
  `gateware/<module>.py` (`BLOCKS`, `PERIPHERALS`, `configure(options)`), `src/**/*.c`
  (NIFs inside `#if __has_include("<x>_csr.h")`) and `csr_headers.json`.

The board's LEDs and buttons are parts for `EHLS.GPIO` (its documentation on HexDocs), described in
`board_gpio.json`: `use EHLS, blocks: [{EHLS.GPIO, board: [:led0, :led1, :button0, :button1]}]`.
An application using one of them gets their pins for its circuit, so the base SoC's LEDs and
buttons, and AtomVM's `gpio` module, are not in that SoC (`examples/lib/gpio_demo.ex`).

The [FPGA virtual LED panel](blocks/virtual-panel/) is an Elixir HLS example for the Dock's USB
keyboard and the 3.5-inch LCD on J6. Its pipeline displays a configurable grid of LEDs in FPGA logic.

## Applications

An application that is a Mix project with this package as a dependency (`mix ehls.new` makes one) is built
and run with elixir-hls' Mix tasks; `AtomVMTang25KHLS.Target` (lib/) does their work with the scripts below:

```sh
mix ehls.setup                   # once for the machine: the base atomvm-tang25k set up in ~/.cache/ehls
mix ehls.doctor                  # the tools and this machine's paths, what is missing
mix ehls.build                   # kernels -> soc -> atomvm -> pack, each only when its inputs changed
mix ehls.run --seconds 20        # build, write AtomVM, atomvmlib and the app when the board lacks them, boot, console
                                 # (for 20 s; without --seconds until Ctrl+C)
mix ehls.flash --standalone      # power on -> the app
mix ehls.console                 # the board's console
```

`mix ehls.run` boots the app from the SPI flash: it writes the pack there only when it changed (about 25 s for
900 KB, with the verify), instead of sending it over the 115200-baud UART on every run (about 10 s per 100 KB).
A change of the CPU's code only builds the pack again (the circuits' files come out the same, so Gowin does not
run). The application's options are in `config :elixir_hls`: `target: :tang25k`, `start: MyApp` (else the app's
name camelized), `gowin: [place: 2]` (GW_PLACE / GW_ROUTE), `gowin: [sdp36: true]` (32/36-bit block RAMs kept
whole), `nif_slice_ms: n` (how long the C of a module placed `on: :nif` or of a loop instance runs before AtomVM's
other processes; elixir-hls' default 2 ms) and `blocks: [...]` (else every dependency that depends on
elixir-hls); the details in `AtomVMTang25KHLS.Target`. This machine's paths, `GOWIN_HOME`, `UART_PORT`, `ATOMVM_TANG25K`, `ZEPHYR_WORKSPACE`,
`CIRCT_BIN`, come from the environment, `config :elixir_hls` (kept in a `config/local.exs` not committed),
`~/.config/ehls/config.exs`, or are found: `~/Gowin_*`, the board's UART in /dev/serial/by-id, the base where
`mix ehls.setup` set it up (`~/.cache/ehls/atomvm_tang25k-<version>`), `~/zephyrproject`, `hlstool` on `PATH`.

The scripts can also be run by hand. An application is then a directory with its sources in `lib/` and an
`hls.env` naming its block
packages (relative to it) and, if it helps the timing, Gowin's placement / routing
algorithms:

```sh
EHLS_BLOCKS=../atomvm-tang25k-usb-host:../atomvm-tang25k-i2s
GW_PLACE=2
```

The scripts run in the application's directory and build into its `build/`; elixir-hls
(`ELIXIR_HLS`) and atomvm-tang25k (`ATOMVM_TANG25K`) are expected next to this directory:

```sh
# once, in atomvm-tang25k: setup_litex.sh, setup_atomvm.sh, build_host.sh;
# CIRCT_BIN: the CIRCT 1.160.0 release binaries' directory (elixir-hls README);
# GOWIN_HOME: the Gowin IDE's directory (atomvm-tang25k README)
H=../atomvm-tang25k-hls/scripts
$H/build_kernel.sh lib/my_app.ex             # elixir-hls: defhls -> SV, checked in simulation
$H/build_soc.sh                              # the SoC (kernels, pipelines, peripherals)
$H/build_atomvm.sh                           # AtomVM with the NIFs -> build/app_atomvm/
$H/flash.sh vm lib                           # AtomVM + atomvmlib into the SPI flash
$H/build_ex.sh my_app MyApp                  # the app pack (start MyApp) -> build/my_app.avm
SECONDS_RUN=20 $H/run.sh my_app              # upload over the UART, boot, console for 20 s
$H/flash.sh app my_app && APP_FROM=flash SECONDS_RUN=20 $H/run.sh my_app   # or the app from the flash
$H/flash.sh bitstream app my_app             # standalone: power on -> the app
```

A new set of defhls functions needs build_kernel.sh, build_soc.sh and the app again; a new
peripheral also moves CSR addresses (build_atomvm.sh and `flash.sh vm` again). Right after
power-on or a flash write the board boots on its own for a few seconds; an upload (run.sh)
started then fails with "unexpected reply": run it again.

## Timing

build_soc.sh checks the timing of every SoC (elixir-hls' Gowin backend:
priv/backend/gowin/check_timing.py, from Gowin's report)
and fails when

* a clock's Fmax is less than 5% above its constraint (`EHLS_FMAX_MARGIN`): it passes the
  tools but has no room for temperature, voltage or the next small change;
* any setup or hold path has negative slack (every path table is read; the report's own
  negative-slack summary leaves out paths between clocks).

run.sh and `flash.sh bitstream` refuse a SoC that has not passed (no `TIMING_OK` in it), so a
marginal FPGA is never used by accident. To go on anyway, the shortfall has to be accepted
on purpose: in the application's hls.env, with the reason in a comment,
`EHLS_TIMING_WAIVE='<regex on "from -> to">'` for given violating paths or
`EHLS_MARGIN_WAIVE='<clock>,...'` for clocks below the margin (then
`$ELIXIR_HLS/priv/backend/gowin/check_timing.py build/soc`), or `EHLS_ACCEPT_TIMING=1` for
one run / flash.

The same design differs by several MHz between Gowin's placement / routing algorithms, and
the best one changes with the design. `scripts/sweep_soc.sh` builds it with several at once
(`SWEEP_PLACES`, default `default 1 2 3`; `SWEEP_ROUTES`), keeps the one with the largest
margin that passes as build/soc and prints the option for hls.env (`GW_PLACE` / `GW_ROUTE`).
Run it when build_soc.sh reports a shortfall or after a large change.

## Examples

`examples/` is one application whose `lib/` holds many examples, each a module with a `start/0`. Most print one line per
check and a last line such as `PUSH OK`. Each needs its own SoC: build the kernels of that one file (below).

- **Functions and values:** `hello.ex`; `kernel_demo.ex` (a `defhls` on the CPU and as a circuit); `level_demo.ex`
  (instances of levels: a call writes, the result is held); `level_wire_demo.ex` (a level wired into a function in a
  stream); `level_pin_demo.ex` (a pin's level wired in); `stream_fn_demo.ex` (a stream function on the CPU and in the FPGA); `state_memory_demo.ex` (a tuple of the state in the
  FPGA's memory, `memory: [:hist]`, read whole from the CPU).
- **Streams:** `join_demo.ex` and `join_graph_demo.ex` (`zip_with`, joins anywhere); `fork_demo.ex` (a stream used twice);
  `call_demo.ex` (an instance called inside an instance).
- **The CPU ends:** `cpu_ends_demo.ex`, `cpu_ends_demo2.ex`, `cpu_ends_demo3.ex` (calls, messages, buffers, `overflow:`);
  `packed_demo.ex` (elements packed in binaries); `push_demo.ex` (one element at a time, `f(:send, :x, value)`).
- **Events:** `events_demo.ex` (`EHLS.PubSub.broadcast` / `EHLS.PubSub.subscribe`); `subscribe_demo.ex` (an instance receiving events);
  `changes_demo.ex` (a value's changes, `filter`); `event_options_demo.ex` (`active:`, `timestamps:`); `agent_demo.ex` (one
  state for several lines, `EHLS.Agent.start_link` / `update` / `get_and_update`).
- **Pins:** `gpio_demo.ex` (the board's LEDs and buttons: LED 0 blinks, each edge of a button an event from an instance,
  printed with its time, LED 1 follows button 0); `button_counter.ex` (a counter of presses in the FPGA with a debounce,
  its low bit on an LED, without the CPU).
- **The virtual panel** ([blocks/virtual-panel/](blocks/virtual-panel/), the Dock's USB keyboard and the LCD):
  `virtual_led_demo.ex` (an LED bitmask rotated from the keyboard); `virtual_parts_demo.ex` (touch controls, a
  seven-segment digit and a PMOD pin wired as FPGA levels).
- **A whole application's circuits:** `fm_bench.ex` (with `fm_bench_coeffs.ex`, `fm_bench_ref.ex`): the FM radio's
  demodulator between CPU ends on fixed data, its output and states compared with the expected ones computed on the
  host at compile time, while states are read, levels written, a stream sent in parts and the instance stopped and
  started; `FM BENCH OK` at the end. Checks a change to elixir-hls's circuits on the board with no antenna and no
  listening.
- **The CPU:** `cpu_placement_demo.ex` (instances placed on the CPU, in Elixir and as C, and the time per element);
  `cpu_levels_demo.ex` (a function on the CPU with a level wired in); `server_demo.ex` (`EHLS.Server` owning instances).

`scripts/sweep_soc.sh` finds a placement where the default one does not meet the timing.

```sh
cd examples && ../scripts/build_kernel.sh lib/gpio_demo.ex && ../scripts/build_soc.sh
../scripts/build_atomvm.sh && ../scripts/flash.sh vm
../scripts/build_ex.sh gpio_demo GpioDemo && ../scripts/run.sh gpio_demo
```

Applications: [atomvm-fm-radio](https://github.com/elixir-hls/atomvm-fm-radio) (a stereo
FM radio whose whole demodulator is Elixir in the FPGA).

## License

Apache-2.0 (see [LICENSE](LICENSE)).
