# FPGA 仮想 LED

`EHLS.VirtualPanel` は、既存の 3.5 インチ ILI9486 に LED グリッドを表示する HLS 出力ブロックです。J6 の既存配線と LCD の外部 5 V 電源を使います。

[デモ](../../examples/lib/virtual_led_demo.ex)では、HID 入力とパネル出力を Elixir HLS で接続します。位置の更新も `@spec` 付きの `def` で記述し、入力から描画まで FPGA 内で実行されます。

```elixir
use EHLS, blocks: [EHLS.HID, EHLS.VirtualPanel]

definstance keyboard_leds do
  hid_key_events()
  |> transform(1, &rotate_leds/2)
  |> virtual_leds_out(1)
end
```

`virtual_leds_out(initial)` は GPIO の `pin_out` と同様に、最新の値を出力レジスタに保持します。入力は `u64` の点灯マスクです。ビット 0 が左上で、右へ進んでから次の行に移ります。例えば `0` は全消灯、`0b0101` はビット 0 と 2 の LED を同時に点灯します。画面にない上位ビットは表示に使いません。リセット時には `initial` を出力します。デモでは `1` を指定しているので、起動時は左上が点灯します。

デモの `rotate_leds/2` は点灯マスクを回路の状態として保持します。`6` を押すと `1 → 2 → 4` と変わり、`4` では逆順に進みます。デモは最大 32 灯で、状態は初期値 `1` の `u32` です。出力ブロックは `u64` を受け取れるので、別の回路から最大 60 灯を制御できます。LCD 描画は出力レジスタの各ビットを信号レベルとして読み取り、変化した窓を更新します。列は 1〜10、行は 1〜6 を指定できます。オプション省略時は 8 列 × 1 行です。

## 部品を配置して端子にする

`parts:` に部品名、`kind:` に種類、`cell: {列, 行}` にグリッド座標を指定します。
セルは 48 × 48 px で、左上が `{0, 0}`、右下のセルが `{9, 5}` です。
ピクセル単位で置くときは `at: {x, y}` を使えます。部品ごとにどちらか一方を指定します。
最大 32 部品を宣言でき、画面外や重複する領域はコンパイル時に検出されます。
`label: "START"` を付けるとセルの下部に表示します。ラベルは最大8文字で、
半角英数字、空白、`_`、`-`、`.` が使えます。小文字は大文字で表示します。
ラベルを使うパネルでは、部品の絵を上部に揃えます。スイッチのタッチ範囲はセル全体です。

| 種類 | 回路側の端子 | 動作 |
| --- | --- | --- |
| `:push` | `input(name)` → `u1` | タッチ中は 1、離すと 0 |
| `:slide` | `input(name)` → `u1` | タッチするたびに ON/OFF が切り替わり、離しても保持 |
| `:led` | `output(name)` ← `u1` | 1 で点灯 |
| `:seven_seg` | `output(name)` ← `u8` | ビット 0〜7 が順に a〜g、dp。各ビットが 1 で点灯 |

```elixir
# config/config.exs
import Config

config :elixir_hls,
  block_options: [
    {EHLS.VirtualPanel,
     parts: [
       lamp: [kind: :led, cell: {2, 1}],
       start: [kind: :push, cell: {2, 4}, label: "START"],
       mode: [kind: :slide, cell: {7, 4}],
       digit: [kind: :seven_seg, cell: {4, 1}]
     ]}
  ]
```

パネルの配置はアプリケーションとパネル回路の両方のコンパイルで使うため、
Mix プロジェクトでは `config :elixir_hls, block_options: ...` に設定します。
グリッドの `columns:` と `rows:` も同じ方法で指定します。

```elixir
use EHLS, blocks: [EHLS.VirtualPanel, {EHLS.GPIO, out: [pmod_mode: "j5:3"]}]

definstance panel_io do
  input(:start) |> output(:lamp)
  input(:mode) |> output(:pmod_mode)
end
```

[混在配置のデモ](../../examples/lib/virtual_parts_demo.ex)はスライドの状態を
PMODとLEDに出し、`@spec` 付きの `def` で7セグのパターンを作ります。タッチの入力は
システムクロック領域の値として公開され、描画とタッチ読取はFPGAが行います。
このデモには値配線に対応した Elixir HLS が必要です。

```sh
cd examples
export EHLS_BLOCKS=../blocks/virtual-panel
export EHLS_BLOCK_OPTIONS="$(elixir virtual_panel_options.exs parts)"
../scripts/build_kernel.sh lib/virtual_parts_demo.ex
../scripts/build_soc.sh
```

## ビルドと実機での確認

デモをビルドするには、パッケージの `circuits/0` と `:sink`、`:port`、`:wire`、`:pins` の端点に対応した Elixir HLS が必要です（確認済みのリビジョンは `0ef21b6`）。Mix プロジェクトを持たないデモは `EHLS_BLOCK_OPTIONS` で配置を渡します。

```sh
cd examples
export EHLS_BLOCKS=../blocks/hid:../blocks/virtual-panel
export EHLS_BLOCK_OPTIONS="$(elixir virtual_panel_options.exs grid)"
../scripts/build_kernel.sh lib/virtual_led_demo.ex
../scripts/build_soc.sh
openFPGALoader -c ft2232 build/soc/gateware/sipeed_tang_primer_25k.fs
```

SRAM にロードするとパイプラインがリセットから動きます。Dock の USB-A に Boot Keyboard を接続し、上段またはテンキーの `4` で逆順、`6` で順方向に 1 個ずつ移動します。先頭で `4` を押すと末尾に、末尾で `6` を押すと先頭に戻ります。HID が押下の変化を送るため、長押しでの繰り返しは起きません。

LCD の待ち時間、SPI の分周、タッチのポーリング周期は、既定のシステムクロック 50 MHz でコンパイルします。SoC の `--sys-clk-freq` を変更する場合は、回路のコンパイル時に `EHLS_PANEL_SYS_CLK_HZ` に同じ周波数を Hz 単位の整数で指定します。

画像はパネルの配置から Elixir で生成し、描画回路の表にします(コンパイラーがブロック RAM に置きます)。J6 への割り当ても EHLS パッケージに含まれます。

## シミュレーション

```sh
bash blocks/virtual-panel/test/spi_word_ehls.sh
bash blocks/virtual-panel/test/run.sh compare
bash blocks/virtual-panel/test/run.sh
bash blocks/virtual-panel/test/run.sh grid
bash blocks/virtual-panel/test/parts.sh
```

LCD の描画・SPI、タッチ読み取りとスイッチ判定は Elixir HLS で記述し、LiteX のビルド時に CIRCT で Verilog を生成します。テストには Elixir HLS のチェックアウトと `CIRCT_BIN` が必要です。テスト用のチェックアウトは `EHLS_SOURCE` で指定できます。Icarus Verilog で送信器のタイミング、初期化、画面と LED 窓の座標・画素列、複数点灯と全消灯を確認します。[設計書](docs/design.md)
