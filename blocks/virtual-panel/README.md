# FPGA 仮想 LED

既存の 3.5 インチ ILI9486 に赤い LED をグリッド表示します。既定は 8 列 × 1 行で、起動時は左上の 1 個が点灯します。Tang Primer 25K Dock の USB-A に Boot Keyboard を接続し、上段またはテンキーの `4` で左へ、`6` で右へ 1 個移動します。複数行では左から右、上の行から下の行の順に進み、全体の先頭と末尾で回り込みます。長押しでは 1 回だけ移動します。デモのビットストリームに CPU は含まれません。

J6 の既存配線と LCD の外部 5 V 電源を使います。タッチの CS は High に保持し、タッチ入力と 7 セグの拡張は [設計書](docs/design.md) に記載しています。

## ビルド

`atomvm-tang25k-hls` のルートで実行します。既存ターゲットと同じ LiteX、LiteX-Boards、Gowin ツールと、隣接する `elixir-hls` チェックアウトを使用します。別の場所にある場合は `ELIXIR_HLS` にパスを指定します。

```sh
export PATH="$GOWIN_HOME/IDE/bin:$PATH"
export QT_QPA_PLATFORM=offscreen
"${LITEX_PYTHON:-python3}" blocks/virtual-panel/examples/keyboard_led.py
```

ビットストリームは `blocks/virtual-panel/build/gateware/keyboard_led.fs` に生成されます。タイミング検査に合格すると `blocks/virtual-panel/build/TIMING_OK` が作られます。

## 列数・行数を設定する

JSON の `columns` に列数、`rows` に行数を指定し、`--layout` で渡します。480 × 320 の画面に 48 × 48 ピクセルの LED を収めるため、列は 1〜10、行は 1〜6 を指定できます。LED は中央寄せで自動配置されます。

たとえば [3 列 × 2 行の設定](examples/layouts/three_by_two.json) は `{"columns": 3, "rows": 2}` です。

```sh
"${LITEX_PYTHON:-python3}" blocks/virtual-panel/examples/keyboard_led.py \
  --layout blocks/virtual-panel/examples/layouts/three_by_two.json \
  --output-dir blocks/virtual-panel/build/grid
```

この構成のビットストリームは `blocks/virtual-panel/build/grid/gateware/keyboard_led.fs` に生成されます。

## 実機で試す

タイミング検査に合格したビットストリームを Dock の FPGA SRAM にロードします。既存のフラッシュは維持されます。

```sh
openFPGALoader -c ft2232 blocks/virtual-panel/build/gateware/keyboard_led.fs
```

LCD に電源を供給し、Dock の USB-A にキーボードを接続します。パネルが表示されたら、左端で `4` を押すと右端に移り、そこで `6` を押すと左端に戻ることを確認します。

## シミュレーション

```sh
bash blocks/virtual-panel/test/run.sh
bash blocks/virtual-panel/test/run.sh grid
```

Icarus Verilog で HID の押下・長押し・解放とエラーレポート、両方向の回り込み、LCD 初期化、全画面と LED 窓の座標・画素列を確認します。
