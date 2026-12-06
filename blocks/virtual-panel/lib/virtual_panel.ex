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
    options = Keyword.validate!(options, columns: 8, rows: 1, parts: [])
    {columns, rows} = {options[:columns], options[:rows]}

    unless columns in 1..10 and rows in 1..6 do
      raise ArgumentError, "VirtualPanel expects 1..10 columns and 1..6 rows"
    end

    parts = options[:parts]

    unless Keyword.keyword?(parts) and length(parts) <= 32 and
             Keyword.keys(parts) == Enum.uniq(Keyword.keys(parts)) do
      raise ArgumentError,
            "VirtualPanel parts must be a keyword list with at most 32 distinct names"
    end

    placed =
      Enum.map(parts, fn {name, opts} ->
        opts = Keyword.validate!(opts, [:kind, :at, :cell, :label])
        kind = Keyword.fetch!(opts, :kind)

        unless kind in [:led, :push, :slide, :seven_seg] do
          raise ArgumentError, "VirtualPanel #{name}: expected :led, :push, :slide or :seven_seg"
        end

        {x, y} = part_position!(name, opts)
        label = Keyword.get(opts, :label, "")

        unless is_binary(label) and Regex.match?(~r/\A[A-Za-z0-9 _.-]{0,8}\z/, label) do
          raise ArgumentError,
                "VirtualPanel #{name}: label must be at most 8 ASCII letters, digits, spaces, underscores, hyphens or periods"
        end

        %{name: name, kind: kind, x: x, y: y, label: String.upcase(label)}
      end)

    for {left, i} <- Enum.with_index(placed),
        right <- Enum.drop(placed, i + 1),
        abs(left.x - right.x) < 48 and abs(left.y - right.y) < 48 do
      raise ArgumentError, "VirtualPanel: #{left.name} overlaps #{right.name}"
    end

    %{columns: columns, rows: rows, parts: placed}
  end

  defp part_position!(name, opts) do
    case {Keyword.fetch(opts, :at), Keyword.fetch(opts, :cell)} do
      {{:ok, {x, y}}, :error}
      when is_integer(x) and x in 0..432 and is_integer(y) and y in 0..272 ->
        {x, y}

      {:error, {:ok, {column, row}}}
      when is_integer(column) and column in 0..9 and is_integer(row) and row in 0..5 ->
        {column * 48, row * 48}

      {{:ok, _}, :error} ->
        raise ArgumentError, "VirtualPanel #{name}: its 48×48 part must fit in the screen"

      {:error, {:ok, _}} ->
        raise ArgumentError, "VirtualPanel #{name}: cell must be {column 0..9, row 0..5}"

      _ ->
        raise ArgumentError, "VirtualPanel #{name}: specify exactly one of :cell or :at"
    end
  end

  @impl true
  def circuits, do: [EHLS.VirtualPanel.Circuits]

  @impl true
  def endpoints(%{parts: parts}) do
    pins = %{
      vp_sclk: {:pins, :out, "j6:3", io_standard: "LVCMOS33"},
      vp_mosi: {:pins, :out, "j6:2", io_standard: "LVCMOS33"},
      vp_lcd_cs: {:pins, :out, "j6:1", io_standard: "LVCMOS33"},
      vp_dc: {:pins, :out, "j6:0", io_standard: "LVCMOS33"},
      vp_reset: {:pins, :out, "j6:4", io_standard: "LVCMOS33"},
      vp_touch_cs: {:pins, :out, "j6:6", io_standard: "LVCMOS33"}
    }

    display = %{
      virtual_leds_out: {:sink, :u64},
      vp_start: {:wire, 1},
      vp_pair: {:wire, 1},
      vp_word: {:wire, 32},
      vp_busy: {:wire, 1},
      vp_lcd_clk: {:wire, 1},
      vp_lcd_data: {:wire, 1},
      vp_scan: {:wire, 8},
      vp_window: {:wire, 8},
      vp_on: {:wire, 1},
      vp_mark: {:wire, 1},
      vp_level: {:wire, 1},
      vp_drawn: {:wire, 1},
      vp_idle: {:wire, 1},
      vp_request: {:wire, 1}
    }

    touch =
      if switches(parts) == [] do
        %{}
      else
        %{
          vp_miso: {:pins, :in, "j6:7", io_standard: "LVCMOS33"},
          vp_touch_select: {:wire, 1},
          vp_touch_clk: {:wire, 1},
          vp_touch_data: {:wire, 1},
          vp_sample: {:wire, 1},
          vp_down: {:wire, 1},
          vp_x: {:wire, 12},
          vp_y: {:wire, 12},
          vp_hit: {:wire, 32},
          vp_pushes: {:wire, 32},
          vp_slides: {:wire, 32}
        }
      end

    hardware = pins |> Map.merge(display) |> Map.merge(touch)

    Enum.reduce(parts, hardware, fn %{name: name, kind: kind}, endpoints ->
      if Map.has_key?(hardware, name),
        do: raise(ArgumentError, "VirtualPanel: reserved part name #{name}")

      endpoint =
        case kind do
          k when k in [:push, :slide] -> {:port, :in, 1}
          :led -> {:port, :out, 1}
          :seven_seg -> {:port, :out, 8}
        end

      Map.put(endpoints, name, endpoint)
    end)
  end

  @doc false
  def switches(parts), do: Enum.filter(parts, &(&1.kind in [:push, :slide]))

  @doc false
  def circuit_options(caller) do
    [{__MODULE__, options}] = EHLS.Blocks.configured([{__MODULE__, []}], caller)
    options(options)
  end

  @impl true
  def table(options),
    do: %{
      last: options[:columns] * options[:rows] - 1,
      named: if(options[:parts] == [], do: 0, else: 1)
    }

  @impl true
  def check_stage(:virtual_leds_out, [initial], %{last: last, named: named}) do
    if named == 1,
      do: raise(ArgumentError, "VirtualPanel parts use output(name) instead of virtual_leds_out")

    unless is_integer(initial) and initial >= 0 and initial < Bitwise.bsl(1, last + 1) do
      raise ArgumentError, "virtual_leds_out: initial value must fit in #{last + 1} LED bits"
    end
  end

  @impl true
  def peripherals, do: []

  @impl true
  def gateware, do: "hls_virtual_panel"
end
