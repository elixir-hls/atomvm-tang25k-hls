defmodule VirtualLedDemo do
  @moduledoc """
  Rotate an LED bitmask using a Dock USB keyboard.
  """

  use EHLS, blocks: [EHLS.HID, {EHLS.VirtualPanel, columns: 8, rows: 3}]

  # Use the configured LED count to wrap at the last LED.
  @last @hw_block_tables["hls_virtual_panel"].last
  if @last >= 32 do
    raise ArgumentError, "The virtual LED demo supports at most 32 LEDs"
  end

  @high_bit 1 <<< @last
  @mask (@high_bit <<< 1) - 1
  @left_top 0x121
  @left_keypad 0x15C
  @right_top 0x123
  @right_keypad 0x15E

  defhls rotate_leds(event :: u32, leds :: u32) :: {[u32], u32} do
    next =
      cond do
        event == @left_top or event == @left_keypad ->
          (leds >>> 1) ||| ((leds &&& 1) <<< @last)

        event == @right_top or event == @right_keypad ->
          ((leds <<< 1) &&& @mask) ||| ((leds &&& @high_bit) >>> @last)

        true ->
          leds
      end

    if next == leds do
      {[], leds}
    else
      {[next], next}
    end
  end

  definstance keyboard_leds do
    hid_key_events()
    |> transform(1, &rotate_leds/2)
    |> virtual_leds_out(1)
  end
end
