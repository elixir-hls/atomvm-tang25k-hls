defmodule VirtualLedDemo do
  @moduledoc """
  Rotate an LED bitmask using a Dock USB keyboard. The first LED is lit
  before the first key with the panel's option `initial: 1`
  (`examples/virtual_panel_options.exs grid`).
  """

  use EHLS, blocks: [EHLS.HID, EHLS.VirtualPanel]

  # Use the configured LED count to wrap at the last LED.
  @last @hw_block_tables["hls_virtual_panel"].last

  unless @last < 32 do
    raise ArgumentError, "The virtual LED demo supports at most 32 LEDs"
  end

  @high_bit 1 <<< @last
  @left_top 0x121
  @left_keypad 0x15C
  @right_top 0x123
  @right_keypad 0x15E

  @spec next_leds(u1, u1, u32) :: u32
  def next_leds(move_left, move_right, leds) do
    case {move_left, move_right, leds} do
      {1, 0, 1} -> @high_bit
      {1, 0, _} -> leds >>> 1
      {0, 1, @high_bit} -> 1
      {0, 1, _} -> leds <<< 1 &&& 0xFFFF_FFFF
      _ -> leds
    end
  end

  @spec rotate_leds(u32, u32) :: {[u32], u32}
  def rotate_leds(event, leds) do
    {move_left, move_right} =
      cond do
        event == @left_top or event == @left_keypad -> {1, 0}
        event == @right_top or event == @right_keypad -> {0, 1}
        true -> {0, 0}
      end

    next = next_leds(move_left, move_right, leds)
    {[next], next}
  end

  definstance keyboard_leds do
    hid_key_events()
    |> transform(1, &rotate_leds/2)
    |> virtual_leds_out()
  end
end
