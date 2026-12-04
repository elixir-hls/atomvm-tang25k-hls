defmodule EHLS.VirtualPanel.PollPorts do
  @moduledoc false
  def soc, do: :litex
  def blocks, do: %{}
  def types, do: %{}
  def waits, do: []
  def gateware, do: "ehls_poll_ports"

  def level_ports(_) do
    %{
      command: %{direction: :in, width: 2, ports: [:command], clock: :sys},
      pins: %{direction: :out, width: 30, ports: [:pins]}
    }
  end
end

defmodule EHLS.VirtualPanel.XPT2046Poll do
  @moduledoc false
  use EHLS, blocks: [EHLS.VirtualPanel.PollPorts]
  import Bitwise

  @divider_reload System.fetch_env!("EHLS_PANEL_TOUCH_DIVIDER_RELOAD") |> String.to_integer()
  @poll_reload System.fetch_env!("EHLS_PANEL_TOUCH_POLL_RELOAD") |> String.to_integer()

  defhls adc_command(index :: u2) :: u24 do
    cond do
      index == 0 -> 0xB10000
      index == 1 -> 0xD10000
      index == 2 -> 0x910000
      true -> 0x900000
    end
  end

  defhls step(command :: u2,
    {cs, sclk, mosi, poll, divider, index, bit, tx, rx, pressure, down, x, y} ::
      {u1, u1, u1, u32, u16, u2, u5, u24, u24, u1, u1, u12, u12}) ::
    {{u1, u1, u1, u1, u1, u1, u12, u12},
     {u1, u1, u1, u32, u16, u2, u5, u24, u24, u1, u1, u12, u12}} do
    grant = command &&& 1
    miso = (command >>> 1) &&& 1
    reload = @divider_reload
    interval = @poll_reload
    next_poll = if poll == 0, do: 0, else: poll - 1

    {next_cs, next_sclk, next_mosi, next_poll, next_divider, next_index, next_bit,
     next_tx, next_rx, next_pressure, next_down, next_x, next_y, sample_valid} =
      cond do
        cs == 1 and grant == 1 and poll == 0 ->
          {0, 0, 1, interval, reload, 0, 0, 0xB10000, 0, pressure, down, x, y, 0}

        cs == 1 ->
          {cs, sclk, mosi, next_poll, divider, index, bit, tx, rx, pressure, down, x, y, 0}

        divider != 0 ->
          {cs, sclk, mosi, next_poll, divider - 1, index, bit, tx, rx, pressure, down, x, y, 0}

        sclk == 0 ->
          {cs, 1, mosi, next_poll, reload, index, bit, tx, (rx <<< 1) ||| miso, pressure, down, x, y, 0}

        bit != 23 ->
          {cs, 0, (tx >>> 22) &&& 1, next_poll, reload, index, bit + 1, tx <<< 1, rx, pressure, down, x, y, 0}

        index == 3 ->
          {1, 0, 0, next_poll, reload, index, bit, tx, rx, pressure, pressure, x, y, 1}

        true ->
          reading = (rx >>> 3) &&& 0xFFF
          following = adc_command(index + 1)
          z1 = if index == 0, do: if(reading >= 80, do: 1, else: 0), else: pressure
          raw_x = if index == 1, do: reading, else: x
          raw_y = if index == 2, do: reading, else: y
          {cs, 0, (following >>> 23) &&& 1, next_poll, reload, index + 1, 0,
           following, 0, z1, down, raw_x, raw_y, 0}
      end

    request = if next_poll == 0 or next_cs == 0, do: 1, else: 0

    {{request, next_cs, next_sclk, next_mosi, sample_valid, next_down, next_x, next_y},
     {next_cs, next_sclk, next_mosi, next_poll, next_divider, next_index, next_bit,
      next_tx, next_rx, next_pressure, next_down, next_x, next_y}}
  end

  definstance poll, on: :fpga do
    input(:command)
    |> to_clocked(:sys)
    |> transform({1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, &step/2,
      initial: {1, 1, 0, 0, 0, 0, 0, 0})
    |> output(:pins)
  end
end
