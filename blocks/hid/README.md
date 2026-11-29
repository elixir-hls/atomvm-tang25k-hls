# Tang Primer 25K の USB HID キーボード

Tang Primer 25K Dock の内蔵 USB Type-A に直結した LS／FS HID Boot Keyboard のキー入力を、`atomvm-tang25k-hls` のパイプラインで扱うブロックです。Dock の D+ (L6) と D− (K6) を LiteX の `usb` リソースから取得します。

## アプリから使う

Mix アプリでは `{:atomvm_tang25k_hid, path: "../atomvm-tang25k-hls/blocks/hid"}` を依存に追加します。ターゲット付属スクリプトを直接使うアプリでは `hls.env` の `EHLS_BLOCKS` に本ディレクトリへのパスを追加します。

```elixir
use EHLS, blocks: [EHLS.HID]

definstance keyboard do
  hid_key_events() |> EHLS.PubSub.broadcast(:hid_key)
end
```

AtomVM で `:ok = EHLS.PubSub.subscribe(:hid_key)` を呼ぶと `{:hid_key, word}` が届きます。`EHLS.HID.decode(word)` は `{:pressed, usage}` または `{:released, usage}` を返します。ビット 8 が押下フラグで、下位 8 ビットは USB HID Keyboard/Keypad の Usage ID です。テンキーの 0 は `0x62`、キーボード上段の 0 は `0x27` です。長押しの繰り返しはアプリ側で実装できます。

GPIO、パイプラインの寿命、PubSub は `atomvm-tang25k-hls` の通常の仕組みを使います。内蔵ポートにつき、イベントソースは一つ宣言し、複数の受信側には PubSub で配信します。USB と SoC のクロック間には 32 イベントの FIFO があります。FIFO が満杯のまま次のレポートを受信すると、途中の変化が失われることがあります。

## テンキー 0 で LED を点灯

`examples/lib/keypad_led.ex` は 0 の押下で基板の LED0 を点灯し、解放で消灯します。AtomVM と Gowin のツールチェーンを設定済みのワークスペースで、次のようにビルドします。

```sh
cd atomvm-tang25k-hls/blocks/hid/examples
H=../../../scripts
"$H/build_kernel.sh" lib/keypad_led.ex
"$H/build_soc.sh"
"$H/build_atomvm.sh"
"$H/build_ex.sh" keypad_led KeypadLed
```

合成したビットストリーム、AtomVM、サンプルを基板のフラッシュに書き込むコマンドです。

```sh
"$H/flash.sh" bitstream vm lib app keypad_led
```

書き込み後にサンプルが起動した状態で、テンキーを Dock の USB-A に接続して 0 を押します。

## 対応範囲と USB コア

付属の USB コアは LS／FS を検出し、構成値 1 の先頭インターフェースを参照します。標準のキーボード経路ではインターフェース 0 に Boot Protocol を設定し、エンドポイント `0x81` から 8 バイトのレポートを取得します。Pi 4 で調査した `0566:3013` はこの記述子構成です。USB ハブ、メディアキー用の追加インターフェース、LED 出力レポートの送信は対象外です。ポーリング間隔は LS で 10 ms、FS で 1 ms です。コアは受信 USB パケットの CRC を検証しません。

USB RTL、ROM イメージとそのソースは [m1nl/usb_hid_host](https://github.com/m1nl/usb_hid_host/tree/5d2bf72472bddc6da71134fa7d29d42a99a02f0a) から Apache-2.0 で取り込み、キーボード機能を有効にして接続しています。Dock の配線は [Sipeed の回路図](https://dl.sipeed.com/fileList/TANG/Primer_25K/02_Schematic/Tang_Primer_25K_Dock_60033_Schematic.pdf) で確認できます。

## キーイベントのシミュレーション

```sh
iverilog -g2012 -s hid_key_events_tb -o /tmp/hid_key_events_tb \
  test/hid_key_events_tb.v gateware/rtl/hid_key_events.v
vvp /tmp/hid_key_events_tb
```
