defmodule CpuEndsDemo2 do
  @moduledoc """
  The rest of `CpuEndsDemo`: state across calls, sizes from the stages' rates, a stream from reset,
  a start from the initial state, and a large transfer. `CPU ENDS OK` at the end.
  """
  use EHLS
  import Bitwise

  # a running sum: the state goes on from word to word
  @spec sum(u32, u32) :: {[u32], u32}
  def sum(x, s) do
    {[s + x &&& 0xFFFF_FFFF], s + x &&& 0xFFFF_FFFF}
  end

  @spec gray(u32) :: u16
  def gray(x) do
    (((x >>> 16) &&& 0xFF) * 77 + ((x >>> 8) &&& 0xFF) * 150 + (x &&& 0xFF) * 29) >>> 8
  end

  @spec fir(tuple(s16, 4)) :: s16
  def fir(w) do
    signed(elem(w, 0) + elem(w, 1) + elem(w, 2) + elem(w, 3), 16)
  end

  @spec count(u32, u32) :: {[u32], u32}
  def count(_x, n) do
    {[n], n + 1 &&& 0xFFFF_FFFF}
  end

  @spec summer(stream(u32)) :: stream(u32)
  definstance summer(words) do
    words |> transform(0, &sum/2)
  end

  @spec decimator(stream(s16)) :: stream(s16)
  definstance decimator(samples) do
    samples |> chunk_every(4, 4, :discard) |> map(&fir/1)
  end

  @spec gray_accel(stream(u32)) :: stream(u16)
  definstance gray_accel(pixels) do
    pixels |> map(&gray/1)
  end

  # from reset, nobody reading: stands still when there is no more room
  definstance waiting do
    ticks(100_000) |> transform(0, &count/2)
  end

  def start do
    parent = self()
    :erlang.spawn_opt(fn -> checks(); send(parent, :done) end, [{:atomvm_heap_growth, :fibonacci}])
    receive do
      :done -> :ok
    end
  end

  defp checks do
    :timer.sleep(50)
    EHLS.Check.compare_stream("state across calls", &sum/2, &summer/1, EHLS.Check.words(256))

    # rates known at compile time
    check("chunk_every(4, 4): a quarter", byte_size(decimator(EHLS.Check.to_binary(EHLS.Check.words(16), 2))) == 8)

    # from reset: the words wait in order, the first is 0 (the stream started at reset)
    waiting_words = for <<w::little-32 <- waiting(:out, 4)>>, do: w
    check("from reset, waiting: in order from 0 #{inspect(waiting_words)}", waiting_words == [0, 1, 2, 3])

    # :stop and :start: from the initial state, on clean links
    _ = summer(EHLS.Check.to_binary([5, 6]))
    summer(:stop)
    summer(:start)
    check("start: the initial state", summer(EHLS.Check.to_binary([7])) == EHLS.Check.to_binary([7]))
    waiting(:stop)
    waiting(:start)
    [z | _] = for <<w::little-32 <- waiting(:out, 2)>>, do: w
    check("start: clean links, from 0 again (#{z})", z == 0)

    # a big one, called from a process that does not hold the list: on AtomVM the messages of a call bring
    # collections, and each copies the whole heap (about 400 ms instead of 7 ms with these 16384 integers held)
    big = EHLS.Check.words(16384)
    bigbin = EHLS.Check.to_binary(big)
    expected = EHLS.Check.to_binary(Enum.map(big, &gray/1), 2)
    me = self()

    spawn(fn ->
      t4 = :erlang.monotonic_time(:millisecond)
      out = gray_accel(bigbin)
      t5 = :erlang.monotonic_time(:millisecond)
      send(me, {:big, out, t5 - t4})
    end)

    receive do
      {:big, out, ms} -> check("#{byte_size(bigbin)} bytes in #{ms} ms", out == expected)
    after
      10_000 -> check("#{byte_size(bigbin)} bytes: an answer", false)
    end

    IO.puts("CPU ENDS #{if :erlang.get(:failed) == :undefined, do: "OK", else: "FAILED"}")
  end

  defp raises(fun) do
    try do
      fun.()
      :nothing
    catch
      :error, reason -> reason
    end
  end

  defp check(label, true), do: IO.puts("ok   #{label}")

  defp check(label, _) do
    :erlang.put(:failed, true)
    IO.puts("FAIL #{label}")
  end
end
