defmodule EHLS.VirtualPanel do
  @moduledoc """
  FPGA-driven virtual LED panel for the ILI9486 display on Dock J6.

  `virtual_leds_out(initial)` holds the latest word on the LED output
  wires. Bit 0 is the upper-left LED; bits increase across each row.
  Configure `:columns` and `:rows` in the block options.
  """
  @behaviour EHLS.Blocks

  @impl true
  def soc, do: :litex

  @impl true
  def blocks, do: %{virtual_leds_out: {:sink, 1}}

  @impl true
  def types, do: %{virtual_leds_out: {:u64, nil}}

  @impl true
  def options(options) do
    options = Keyword.validate!(options, columns: 8, rows: 1)
    {columns, rows} = {options[:columns], options[:rows]}

    unless columns in 1..10 and rows in 1..6 do
      raise ArgumentError, "VirtualPanel expects 1..10 columns and 1..6 rows"
    end

    options
  end

  @impl true
  def table(options), do: %{last: options[:columns] * options[:rows] - 1}

  @impl true
  def check_stage(:virtual_leds_out, [initial], %{last: last}) do
    unless is_integer(initial) and initial >= 0 and initial < Bitwise.bsl(1, last + 1) do
      raise ArgumentError, "virtual_leds_out: initial value must fit in #{last + 1} LED bits"
    end
  end

  @impl true
  def peripherals, do: []

  @impl true
  def gateware, do: "hls_virtual_panel"
end
