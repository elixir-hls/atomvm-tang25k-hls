defmodule LevelWireVolume do
  @moduledoc "An instance of levels in a module of its own, wired into LevelWireDemo's instances."
  use EHLS

  @spec volume_hw(u9) :: u9
  definstance volume_hw(v), initial: 2 do
    v
  end
end

defmodule LevelWireDemo do
  @moduledoc """
  A level wired into a function placed in a stream (elixir-hls EHLS.Level): `scale` takes a stream
  value and a level; the kernel reads the level's result when it takes each value, so a call of the
  instance of levels changes what the stream gets from the next value on.
  """
  use EHLS

  @spec scale(s16, u9) :: s16
  def scale(x, k) do
    signed(x * k, 16)
  end

  @spec offset(s8, s16) :: s16
  def offset(b, x) do
    signed(x + b, 16)
  end

  @spec k_hw(u9) :: u9
  definstance k_hw(v), initial: 3 do
    v
  end

  @spec b_hw(s8) :: s8
  definstance b_hw(v), initial: -5 do
    v
  end

  # the stream in the first place, the level in the other
  @spec scaler(stream(s16)) :: stream(s16)
  definstance scaler(words) do
    words |> map(&scale(&1, k_hw(:value))) |> map(&offset(b_hw(:value), &1))
  end

  # an instance of levels of another module
  @spec louder(stream(s16)) :: stream(s16)
  definstance louder(words) do
    words |> map(&scale(&1, LevelWireVolume.volume_hw(:value)))
  end

  def start do
    run()
  catch
    kind, e -> IO.puts("wire: #{inspect(kind)} #{inspect(e)}")
  end

  defp run do
    xs = [1, 2, -3, 100]
    show("scaler(#{inspect(xs)}) with k 3, b -5", scaler(xs))
    k_hw(10)
    b_hw(7, wait: false)
    show("after k_hw(10), b_hw(7): scaler", scaler(xs))
    show("louder with volume 2", louder(xs))
    LevelWireVolume.volume_hw(4)
    show("after volume_hw(4): louder", louder(xs))
    k_hw(:stop)
    show("k_hw stopped, its result kept: scaler", scaler(xs))
    k_hw(:start)
    show("k_hw started again, back to initial: 3: scaler", scaler(xs))
    IO.puts("wire: done")
  end

  defp show(what, v), do: IO.puts("wire: #{what} -> #{inspect(v)}")
end
