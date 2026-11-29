defmodule KeypadLed do
  use EHLS, blocks: [EHLS.HID, {EHLS.GPIO, board: [:led0]}]

  @keypad_zero 0x62

  definstance keyboard do
    hid_key_events() |> EHLS.PubSub.broadcast(:hid_key)
  end

  def start do
    :ok = EHLS.PubSub.subscribe(:hid_key)
    :ok = EHLS.GPIO.write(:led0, 0)
    loop()
  end

  defp loop do
    receive do
      {:hid_key, word} ->
        case EHLS.HID.decode(word) do
          {:pressed, @keypad_zero} -> EHLS.GPIO.write(:led0, 1)
          {:released, @keypad_zero} -> EHLS.GPIO.write(:led0, 0)
          _ -> :ok
        end

        loop()
    end
  end
end
