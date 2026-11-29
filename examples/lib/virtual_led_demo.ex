defmodule VirtualLedDemo do
  @moduledoc """
  Rotate an LED bitmask using a Dock USB keyboard.
  """

  use EHLS, blocks: [EHLS.HID, {EHLS.VirtualPanel, columns: 8, rows: 3}]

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

  defhls next_leds(1 :: u1, 0 :: u1, 1 :: u32) :: u32 do
    @high_bit
  end

  defhls next_leds(1 :: u1, 0 :: u1, leds :: u32) :: u32 do
    leds >>> 1
  end

  defhls next_leds(0 :: u1, 1 :: u1, leds :: u32) :: u32 when leds == @high_bit do
    1
  end

  defhls next_leds(0 :: u1, 1 :: u1, leds :: u32) :: u32 do
    leds <<< 1
  end

  defhls next_leds(_move_left :: u1, _move_right :: u1, leds :: u32) :: u32 do
    leds
  end

  defhls rotate_leds(event :: u32, leds :: u32) :: {[u32], u32} do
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
    |> virtual_leds_out(1)
  end
end
