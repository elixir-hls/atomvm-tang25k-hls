defmodule VirtualPartsDemo do
  @moduledoc """
  Connect touch controls, a seven-segment digit and a PMOD pin as FPGA levels.
  """

  use EHLS,
    blocks: [
      {EHLS.VirtualPanel,
       parts: [
         digit: [kind: :seven_seg, cell: {4, 1}, label: "MODE"],
         pressed_led: [kind: :led, cell: {2, 1}, label: "PRESSED"],
         mode_led: [kind: :led, cell: {7, 1}, label: "ENABLED"],
         push: [kind: :push, cell: {2, 4}, label: "PUSH"],
         mode: [kind: :slide, cell: {7, 4}, label: "SLIDE"]
       ]},
      {EHLS.GPIO, out: [pmod_mode: "j5:3"]}
    ]

  # Segment bits are a, b, c, d, e, f, g and dp, starting at bit 0.
  defhls digit_pattern(mode :: u1) :: u8 do
    case mode do
      0 -> 0b00111111
      _ -> 0b00000110
    end
  end

  definstance panel do
    input(:push) |> output(:pressed_led)
    mode = input(:mode)
    mode |> output(:mode_led)
    mode |> output(:pmod_mode)
    mode |> digit_pattern() |> output(:digit)
  end
end
