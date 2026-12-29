defmodule EHLS.VirtualPanel.LayoutCircuits do
  @moduledoc false
  alias EHLS.VirtualPanel
  alias EHLS.VirtualPanel.Art

  defmacro define_levels do
    %{parts: parts, initial: initial} = VirtualPanel.circuit_options(__CALLER__)
    levels(parts, initial)
  end

  defmacro define_touch do
    %{parts: parts} = VirtualPanel.circuit_options(__CALLER__)

    case VirtualPanel.switches(parts) do
      [] ->
        quote do
          definstance lcd_pins, on: :fpga do
            input(:vp_lcd_clk) |> output(:vp_sclk)
            input(:vp_lcd_data) |> output(:vp_mosi)
            (1 :: u1) |> output(:vp_touch_cs)
            (0 :: u1) |> output(:vp_request)
          end
        end

      switches ->
        quote do
          unquote(touch_inputs(switches))
          unquote(touch_outputs(switches))

          definstance touch_poll, on: :fpga do
            # The ADC changes MISO on the falling SPI edge. At the board clock
            # it settles through the synchronizer before the rising edge.
            {input(:vp_idle), input(:vp_miso) |> sync(:sys)}
            |> to_clocked(:sys)
            |> transform({1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, &poll_step/2,
              initial: {1, 1, 0, 0, 0, 0, 0, 0}
            )
            |> output([
              :vp_request,
              :vp_touch_select,
              :vp_touch_clk,
              :vp_touch_data,
              :vp_sample,
              :vp_down,
              :vp_x,
              :vp_y
            ])
          end

          definstance touch_switches, on: :fpga do
            {input(:vp_sample), input(:vp_down), input(:vp_hit)}
            |> to_clocked(:sys)
            |> transform(0, &switch_step/2)
            |> output([:vp_pushes, :vp_slides])
          end

          definstance shared_pins, on: :fpga do
            {input(:vp_touch_select), input(:vp_lcd_clk), input(:vp_lcd_data),
             input(:vp_touch_clk), input(:vp_touch_data)}
            |> spi_pins()
            |> output([:vp_touch_cs, :vp_sclk, :vp_mosi])
          end
        end
    end
  end

  defp levels([], initial) do
    quote do
      @spec led_at({u64, u8}) :: u1
      def led_at({levels, slot}) do
        levels >>> slot &&& 1
      end

      definstance drawing_levels, on: :fpga do
        leds = input(:virtual_leds_out) |> to_value(initial: unquote(initial))
        {leds, input(:vp_scan)} |> led_at() |> output(:vp_level)
      end
    end
  end

  defp levels(parts, _initial) do
    slot = Macro.var(:slot, nil)

    switch_indices =
      parts
      |> VirtualPanel.switches()
      |> Enum.with_index()
      |> Map.new(fn {part, index} -> {part.name, index} end)

    {entries, _} =
      Enum.map_reduce(parts, 0, fn %{name: name, kind: kind}, first ->
        width = if kind == :seven_seg, do: 8, else: 1
        {{name, kind, Macro.var(:"part_#{first}", nil), width, first}, first + width}
      end)

    {fields, types, inputs, selections} =
      for {name, kind, field, width, first} <- entries, reduce: {[], [], [], []} do
        {fields, types, inputs, selections} ->
          {field, type, input, shift} =
            case kind do
              kind when kind in [:slide, :push] ->
                wire = if kind == :slide, do: :vp_slides, else: :vp_pushes

                {field, Macro.var(:u32, nil), quote(do: input(unquote(wire))),
                 Map.fetch!(switch_indices, name)}

              _ ->
                {field, Macro.var(:"u#{width}", nil), quote(do: input(unquote(name))),
                 quote(do: unsigned(unquote(slot) - unquote(first), 8))}
            end

          value =
            quote do
              if unquote(slot) >= unquote(first) and unquote(slot) < unquote(first + width),
                do: unquote(field) >>> unquote(shift) &&& 1,
                else: 0
            end

          {[field | fields], [type | types], [input | inputs], [value | selections]}
      end

    selection = or_all(selections)

    quote do
      @spec led_at(unquote({:{}, [], [Macro.var(:u8, nil) | types]})) :: u1
      def led_at(unquote({:{}, [], [slot | fields]})) do
        unquote(selection)
      end

      definstance drawing_levels, on: :fpga do
        unquote({:{}, [], [quote(do: input(:vp_scan)) | inputs]})
        |> led_at()
        |> output(:vp_level)
      end
    end
  end

  defp touch_inputs(switches) do
    x = Macro.var(:x, nil)
    y = Macro.var(:y, nil)

    hits =
      for {part, index} <- Enum.with_index(switches) do
        {x_min, x_max, y_min, y_max} = Art.raw_bounds(part)

        quote do
          if unquote(x) >= unquote(x_min) and unquote(x) <= unquote(x_max) and
               unquote(y) >= unquote(y_min) and unquote(y) <= unquote(y_max),
             do: unquote(Bitwise.bsl(1, index)),
             else: 0
        end
      end

    quote do
      @spec hit_mask({u12, u12}) :: u32
      def hit_mask({unquote(x), unquote(y)}) do
        unquote(or_all(hits))
      end

      definstance touch_hit, on: :fpga do
        {input(:vp_x), input(:vp_y)} |> hit_mask() |> output(:vp_hit)
      end
    end
  end

  defp touch_outputs(switches) do
    for {%{name: name, kind: kind}, index} <- Enum.with_index(switches) do
      extract = :"switch_bit_#{index}"
      instance = :"switch_port_#{index}"
      wire = if kind == :slide, do: :vp_slides, else: :vp_pushes

      quote do
        @spec unquote(extract)(u32) :: u1
        def unquote(extract)(mask) do
          mask >>> unquote(index) &&& 1
        end

        definstance unquote(instance)(), on: :fpga do
          input(unquote(wire)) |> unquote(extract)() |> output(unquote(name))
        end
      end
    end
    |> then(&{:__block__, [], &1})
  end

  defp or_all(terms),
    do: Enum.reduce(terms, fn term, acc -> quote(do: unquote(term) ||| unquote(acc)) end)
end
