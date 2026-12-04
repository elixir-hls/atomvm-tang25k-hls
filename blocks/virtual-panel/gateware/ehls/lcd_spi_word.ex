defmodule EHLS.VirtualPanel.SPIWordPorts do
  @moduledoc false
  def soc, do: :litex
  def blocks, do: %{}
  def types, do: %{}
  def waits, do: []
  def gateware, do: "ehls_lcd_spi_word_ports"

  def level_ports(_) do
    %{
      command: %{direction: :in, width: 34, ports: [:command], clock: :sys},
      pins: %{direction: :out, width: 3, ports: [:pins]}
    }
  end
end

defmodule EHLS.VirtualPanel.SPIWord do
  @moduledoc false
  use EHLS, blocks: [EHLS.VirtualPanel.SPIWordPorts]
  import Bitwise

  @divider_reload System.fetch_env!("EHLS_PANEL_LCD_DIVIDER_RELOAD") |> String.to_integer()

  # Command bit order: start, pair, word (32 bits).
  # Counter and shift state are kept separately from the registered pin outputs.
  defhls step(command :: u34, {busy, sclk, mosi, shift, remaining, divider} ::
            {u1, u1, u1, u32, u5, u16}) :: {u3, {u1, u1, u1, u32, u5, u16}} do
    start = command &&& 1
    pair = (command >>> 1) &&& 1
    word = (command >>> 2) &&& 0xFFFFFFFF
    reload = @divider_reload

    {busy, sclk, mosi, shift, remaining, divider} =
      cond do
        busy == 0 and start == 1 and pair == 1 ->
          {1, sclk, (word >>> 31) &&& 1, word, 31, reload}

        busy == 0 and start == 1 ->
          {1, sclk, (word >>> 15) &&& 1, word <<< 16, 15, reload}

        busy == 0 ->
          {busy, sclk, mosi, shift, remaining, divider}

        divider != 0 ->
          {busy, sclk, mosi, shift, remaining, divider - 1}

        sclk == 0 ->
          {busy, 1, mosi, shift, remaining, reload}

        remaining == 0 ->
          {0, 0, mosi, shift, remaining, reload}

        true ->
          {busy, 0, (shift >>> 30) &&& 1, shift <<< 1, remaining - 1, reload}
      end

    {busy ||| (sclk <<< 1) ||| (mosi <<< 2), {busy, sclk, mosi, shift, remaining, divider}}
  end

  definstance transmit, on: :fpga do
    input(:command)
    |> to_clocked(:sys)
    |> transform({0, 0, 0, 0, 0, 0}, &step/2)
    |> output(:pins)
  end
end
