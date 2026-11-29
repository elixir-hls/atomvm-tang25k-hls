defmodule VirtualLedDemo do
  @moduledoc """
  Move a lit LED around a configurable grid using a Dock USB keyboard.
  """

  use EHLS, blocks: [EHLS.HID, {EHLS.VirtualPanel, columns: 8, rows: 3}]

  # Use the validated layout from the block options for the wrap point.
  @last @hw_block_tables["hls_virtual_panel"].last
  @left_top 0x121
  @left_keypad 0x15C
  @right_top 0x123
  @right_keypad 0x15E

  defhls move(event :: u32, position :: u6) :: {[u6], u6} do
    if event == @left_top or event == @left_keypad do
      next = if position == 0, do: @last, else: position - 1
      {[next], next}
    else
      if event == @right_top or event == @right_keypad do
        next = if position == @last, do: 0, else: position + 1
        {[next], next}
      else
        {[], position}
      end
    end
  end

  definstance panel do
    hid_key_events()
    |> transform(0, &move/2)
    |> virtual_panel()
  end
end
