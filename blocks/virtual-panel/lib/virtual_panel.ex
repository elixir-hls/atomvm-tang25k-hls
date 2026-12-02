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
    unless Keyword.keyword?(parts) and length(parts) <= 32 and Keyword.keys(parts) == Enum.uniq(Keyword.keys(parts)) do
      raise ArgumentError, "VirtualPanel parts must be a keyword list with at most 32 distinct names"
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
          raise ArgumentError, "VirtualPanel #{name}: label must be at most 8 ASCII letters, digits, spaces, underscores, hyphens or periods"
        end

        %{name: name, kind: kind, x: x, y: y, label: String.upcase(label)}
      end)

    for {left, i} <- Enum.with_index(placed), right <- Enum.drop(placed, i + 1),
        abs(left.x - right.x) < 48 and abs(left.y - right.y) < 48 do
      raise ArgumentError, "VirtualPanel: #{left.name} overlaps #{right.name}"
    end

    %{columns: columns, rows: rows, parts: placed}
  end

  defp part_position!(name, opts) do
    case {Keyword.fetch(opts, :at), Keyword.fetch(opts, :cell)} do
      {{:ok, {x, y}}, :error} when is_integer(x) and x in 0..432 and is_integer(y) and y in 0..272 ->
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
  def level_ports(%{parts: parts}) do
    Map.new(parts, fn %{name: name, kind: kind} ->
      port =
        case kind do
          k when k in [:push, :slide] -> %{direction: :in, width: 1, ports: [name], clock: :sys}
          :led -> %{direction: :out, width: 1, ports: [name]}
          :seven_seg -> %{direction: :out, width: 8, ports: [name]}
        end

      {name, port}
    end)
  end

  @impl true
  def table(options), do: %{last: options[:columns] * options[:rows] - 1, named: if(options[:parts] == [], do: 0, else: 1)}

  @impl true
  def check_stage(:virtual_leds_out, [initial], %{last: last, named: named}) do
    if named == 1, do: raise(ArgumentError, "VirtualPanel parts use output(name) instead of virtual_leds_out")
    unless is_integer(initial) and initial >= 0 and initial < Bitwise.bsl(1, last + 1) do
      raise ArgumentError, "virtual_leds_out: initial value must fit in #{last + 1} LED bits"
    end
  end

  @impl true
  def peripherals, do: []

  @impl true
  def gateware, do: "hls_virtual_panel"
end
