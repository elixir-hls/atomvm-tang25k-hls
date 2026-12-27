defmodule VirtualPartsDemo do
  @moduledoc """
  Connect touch controls, a seven-segment digit and a PMOD pin as FPGA levels.
  """

  use EHLS,
    blocks: [
      EHLS.VirtualPanel,
      {EHLS.GPIO, out: [pmod_mode: "j5:3"]}
    ]

  # Segment bits are a, b, c, d, e, f, g and dp, starting at bit 0.
  @spec digit_pattern(u1) :: u8
  def digit_pattern(mode) do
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
