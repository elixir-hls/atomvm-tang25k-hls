defmodule SubscribeDemo do
  @moduledoc """
  An instance receiving events (elixir-hls): `ticker` publishes a count 100 times a second;
  `doubler` subscribes to it, doubles each and publishes the result; `last` keeps the latest of them
  (hold).
  """
  use EHLS

  @spec count(u32, u16) :: {[u16], u16}
  def count(_x, n) do
    {[n + 1 &&& 0xFFFF], n + 1 &&& 0xFFFF}
  end

  @spec dbl(u32) :: u32
  def dbl(x) do
    x * 2 &&& 0xFFFF_FFFF
  end

  definstance ticker do
    ticks(100) |> transform(0, &count/2) |> EHLS.PubSub.broadcast(:tick)
  end

  definstance doubler do
    EHLS.PubSub.subscribe(:tick) |> map(&dbl/1) |> EHLS.PubSub.broadcast(:doubled)
  end

  definstance last do
    EHLS.PubSub.subscribe(:doubled) |> map(&dbl/1) |> hold(:v)
  end

  def start do
    run()
  catch
    kind, e -> IO.puts("subscribe: #{inspect(kind)} #{inspect(e)}")
  end

  defp run do
    :ok = EHLS.PubSub.subscribe(:tick)
    :ok = EHLS.PubSub.subscribe(:doubled)
    # what came before both subscriptions were in place
    :timer.sleep(30)
    flush()
    pairs = for _ <- 1..10, do: {next(:tick), next(:doubled)}
    show("10 ticks and what doubler published", pairs)
    show("each doubled", :lists.all(fn {t, d} -> d == 2 * t end, pairs))
    :timer.sleep(50)
    v = last(:value, :v)
    show("last(:value, :v), 4 times a recent tick", {v, rem(v, 4) == 0})
    IO.puts("subscribe: done")
  end

  defp flush do
    receive do
      {_, _} -> flush()
    after
      0 -> :ok
    end
  end

  defp next(topic) do
    receive do
      {^topic, v} -> v
    after
      2000 -> :timeout
    end
  end

  defp show(what, v), do: IO.puts("subscribe: #{what} -> #{inspect(v)}")
end
