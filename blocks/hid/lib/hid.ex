defmodule EHLS.HID do
  @moduledoc """
  USB Boot Keyboard input from the Tang Primer 25K Dock's USB-A port.

  `hid_key_events()` emits a 9-bit word for each key transition.
  The low byte is the USB HID Keyboard/Keypad usage ID.
  Bit 8 is set for a press and clear for a release.
  """
  @behaviour EHLS.Blocks

  @impl true
  def soc, do: :litex

  @impl true
  def blocks, do: %{hid_key_events: {:source, 0}}

  @impl true
  def peripherals, do: []

  @impl true
  def gateware, do: "hls_hid"

  @doc "Decodes a pipeline word into a key action and a HID usage ID."
  @spec decode(0..511) :: {:pressed | :released, 0..255}
  def decode(word) when word >= 256 and word <= 511, do: {:pressed, word - 256}
  def decode(word) when word >= 0 and word < 256, do: {:released, word}
end
