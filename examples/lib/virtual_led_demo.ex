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

  defhls next_leds(0 :: u1, 1 :: u32) :: u32 do
    @high_bit
  end

  defhls next_leds(0 :: u1, leds :: u32) :: u32 do
    leds >>> 1
  end

  defhls next_leds(_right :: u1, leds :: u32) :: u32 do
    high_bit = @high_bit

    case leds do
      ^high_bit -> 1
      _ -> leds <<< 1
    end
  end

  defhls rotate_leds(event :: u32, leds :: u32) :: {[u32], u32} do
    next =
      cond do
        event == @left_top or event == @left_keypad -> next_leds(0, leds)
        event == @right_top or event == @right_keypad -> next_leds(1, leds)
        true -> leds
      end

    case next == leds do
      true -> {[], leds}
      _ -> {[next], next}
    end
  end

  definstance keyboard_leds do
    hid_key_events()
    |> transform(1, &rotate_leds/2)
    |> virtual_leds_out(1)
  end
end
