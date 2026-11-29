defmodule VirtualLedDemo do
  @moduledoc """
  Rotate an LED bitmask using a Dock USB keyboard.
  """

  use EHLS, blocks: [EHLS.HID, {EHLS.VirtualPanel, columns: 8, rows: 3}]

  # Use the configured LED count to wrap at the last LED.
  @last @hw_block_tables["hls_virtual_panel"].last
  @high_bit 1 <<< @last
  @mask (@high_bit <<< 1) - 1
  @left_top 0x121
  @left_keypad 0x15C
  @right_top 0x123
  @right_keypad 0x15E

  # HLS state fields are at most 32 bits. Together these hold the LED mask.
  defhls rotate_leds(event :: u32, {low, high} :: {u32, u32}) :: {[u64], {u32, u32}} do
    leds = (high <<< 32) ||| low

    next =
      cond do
        event == @left_top or event == @left_keypad ->
          (leds >>> 1) ||| (unsigned(leds, 1) <<< @last)

        event == @right_top or event == @right_keypad ->
          ((unsigned(leds, 63) <<< 1) &&& @mask) ||| ((leds &&& @high_bit) >>> @last)

        true ->
          leds
      end

    if next == leds do
      {[], {low, high}}
    else
      {[next], {unsigned(next, 32), unsigned(next >>> 32, 32)}}
    end
  end

  definstance keyboard_leds do
    hid_key_events()
    |> transform({1, 0}, &rotate_leds/2)
    |> virtual_leds_out(1)
  end
end
