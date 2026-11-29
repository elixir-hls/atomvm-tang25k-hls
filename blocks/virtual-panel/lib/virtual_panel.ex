defmodule EHLS.VirtualPanel do
  @moduledoc """
  FPGA-driven virtual LED panel for the ILI9486 display on Dock J6.

  `virtual_panel()` consumes the zero-based index of the
  lit LED in row-major order. Configure `:columns` and `:rows` in
  the block options. The first LED is lit at reset.
  """
  @behaviour EHLS.Blocks

  @impl true
  def soc, do: :litex

  @impl true
  def blocks, do: %{virtual_panel: {:sink, 0}}

  @impl true
  def types, do: %{virtual_panel: {:u6, nil}}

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
  def peripherals, do: []

  @impl true
  def gateware, do: "hls_virtual_panel"
end
