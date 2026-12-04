defmodule EHLS.VirtualPanel.TouchPorts do
  @moduledoc false
  def soc, do: :litex
  def blocks, do: %{}
  def types, do: %{}
  def waits, do: []
  def gateware, do: "ehls_touch_ports"

  def level_ports(_) do
    %{
      command: %{direction: :in, width: 34, ports: [:command], clock: :sys},
      pins: %{direction: :out, width: 64, ports: [:pins]}
    }
  end
end

defmodule EHLS.VirtualPanel.TouchSwitches do
  @moduledoc false
  use EHLS, blocks: [EHLS.VirtualPanel.TouchPorts]
  import Bitwise

  # The low two bits carry sample_valid and down, followed by the hit mask.
  defhls step(command :: u34, {pushes, slides, previous_hit, previous_push, older_push,
                              previous_down, older_down, held} ::
                              {u32, u32, u32, u32, u32, u1, u1, u1}) ::
    {{u32, u32}, {u32, u32, u32, u32, u32, u1, u1, u1}} do
    valid = command &&& 1
    down = (command >>> 1) &&& 1
    hit = command >>> 2
    push_hit = if down == 1, do: hit, else: 0

    if valid == 1 do
      next_pushes = (push_hit &&& previous_push) ||| (pushes &&& (push_hit ||| previous_push ||| older_push))
      {next_slides, next_held} =
        cond do
          held == 0 and down == 1 and previous_down == 1 and hit == previous_hit ->
            {bxor(slides, hit), 1}

          down == 0 and previous_down == 0 and older_down == 0 ->
            {slides, 0}

          true ->
            {slides, held}
        end

      {{next_pushes, next_slides},
       {next_pushes, next_slides, hit, push_hit, previous_push, down, previous_down, next_held}}
    else
      {{pushes, slides},
       {pushes, slides, previous_hit, previous_push, older_push, previous_down, older_down, held}}
    end
  end

  definstance switches, on: :fpga do
    input(:command)
    |> to_clocked(:sys)
    |> transform(0, &step/2)
    |> output(:pins)
  end
end
