"""Compile EHLS panel controllers for the LiteX panel wiring."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from types import SimpleNamespace

from migen import ClockDomain, Module, Signal
from migen.fhdl import verilog


ROOT = Path(__file__).resolve().parent / "ehls"


def build_spi_word(output, *, half_period):
    return build_controller(output, "lcd_spi_word", "ehls_spi_word", 34, 3,
                            LCD_DIVIDER_RELOAD=half_period - 1)


def build_touch(output, *, half_period, poll_interval):
    return [
        *build_controller(output, "xpt2046_poll", "ehls_xpt2046_poll", 2, 30,
                          TOUCH_DIVIDER_RELOAD=half_period - 1, TOUCH_POLL_RELOAD=poll_interval - 1),
        *build_controller(output, "touch_switches", "ehls_touch_switches", 34, 64),
    ]


def build_display(output, *, ticks_per_ms, spi_half_period, art, spi_gap=32):
    # The renderer reads the art file (hex words) as a table in block RAM.
    return [
        *build_spi_word(output, half_period=spi_half_period),
        *build_controller(output, "virtual_led_panel", "ehls_virtual_led_panel", 42, 80,
                          TICKS_PER_MS=ticks_per_ms, SPI_GAP_RELOAD=spi_gap - 1,
                          ART=Path(art).resolve()),
    ]


def build_controller(output, source_name, module_name, input_width, output_width, **settings):
    compiler = Path(os.environ.get("ELIXIR_HLS", ROOT.parents[4] / "elixir-hls")).resolve()
    backend = compiler / "priv/backend/litex"
    if str(backend) not in sys.path:
        sys.path.insert(0, str(backend))
    from hls_wiring import LevelWiring

    output = Path(output).resolve()
    output.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix=f"{source_name}-", dir=output) as work:
        build = Path(work)
        env = {**os.environ, "EHLS_OUT_DIR": work, "EHLS_SOC": "litex", "MIX_ENV": "prod"}
        env.update({f"EHLS_PANEL_{name}": str(value) for name, value in settings.items()})
        env.pop("MIX_EXS", None)
        subprocess.run(["mix", "run", "--no-start", str(ROOT / f"{source_name}.ex")],
                       cwd=compiler, env=env, check=True)

        for mlir in build.glob("*.comb.mlir"):
            subprocess.run(["bash", compiler / "priv/compile_comb.sh", mlir], env=env, check=True)

        top = Module()
        top.clock_domains.cd_sys = ClockDomain("sys")
        command = Signal(input_width, name="command")
        pins = Signal(output_width, name="pins")
        provider = SimpleNamespace(level_input=lambda soc, name: command,
                                   level_output=lambda soc, name: pins)
        sources = []
        soc = SimpleNamespace(platform=SimpleNamespace(add_source=sources.append))
        wiring_file, = build.glob("*.wiring")
        wiring = json.loads(wiring_file.read_text())
        provider_name = wiring["nodes"][0]["ports"][0]["provider"]
        top.submodules.wiring = LevelWiring(soc, wiring, {provider_name: provider}, build)
        ios = {command, pins, top.cd_sys.clk, top.cd_sys.rst}
        generated = [output / f"{module_name}.v"]
        converted = verilog.convert(top, ios, name=module_name)
        source = converted.main_source
        # A block RAM's initial contents are a data file read with $readmemh. Name it by its
        # absolute path, since the synthesis tool reads it from its own build directory.
        for name, content in converted.data_files.items():
            data = output / f"{module_name}_{name}"
            data.write_text(content)
            literal = data.as_posix().replace("\\", "\\\\").replace('"', '\\"')
            source = source.replace(f'$readmemh("{name}"', f'$readmemh("{literal}"')
        generated[0].write_text(source)

        for source in map(Path, sources):
            target = output / source.name
            target.write_bytes(source.read_bytes())
            generated.append(target)

        for report in build.glob("*.state.log"):
            (output / report.name).write_bytes(report.read_bytes())

    return generated


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output")
    modes = parser.add_subparsers(dest="mode", required=True)

    spi = modes.add_parser("spi")
    spi.add_argument("--half-period", type=int, required=True)
    touch = modes.add_parser("touch")
    touch.add_argument("--half-period", type=int, required=True)
    touch.add_argument("--poll-interval", type=int, required=True)
    display = modes.add_parser("display")
    display.add_argument("--ticks-per-ms", type=int, required=True)
    display.add_argument("--spi-half-period", type=int, required=True)
    display.add_argument("--art", required=True, help="art ROM file of hex words")
    display.add_argument("--spi-gap", type=int, default=32)
    options = vars(parser.parse_args())
    mode = options.pop("mode")
    {"spi": build_spi_word, "touch": build_touch, "display": build_display}[mode](**options)
