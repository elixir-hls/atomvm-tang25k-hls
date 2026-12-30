defmodule StateMemoryDemo do
  @moduledoc """
  Tuples of the state in the FPGA's memory (elixir-hls): the compiler puts a large one, `line/2`'s of 512 samples, in block
  RAM by itself; `block_ram(...)` around the initial value puts a small one there. The state goes on from call to call.
  Checked against the same functions run on the CPU, after each of a few calls. `STATE MEMORY OK` at the end.
  """
  use EHLS
  import Bitwise

  # a 3-tap sum over a ring buffer of the last 8 samples
  @spec fir(s16, {u8, tuple(s16, 8)}) :: {[s32], {u8, tuple(s16, 8)}}
  def fir(x, {pos, hist}) do
    acc = for k <- 1..3, reduce: x do
      acc -> acc + elem(hist, (pos - k) &&& 7)
    end

    {[acc], {pos + 1 &&& 0xFF, put_elem(hist, pos &&& 7, x)}}
  end

  # the whole state one memory
  @spec last4(u8, tuple(u8, 4)) :: {[u8], tuple(u8, 4)}
  def last4(x, h) do
    {[elem(h, 3)], put_elem(h, x &&& 3, x)}
  end

  # the sample of 512 before
  @spec line(s16, {u9, tuple(s16, 512)}) :: {[s16], {u9, tuple(s16, 512)}}
  def line(x, {pos, hist}) do
    {[elem(hist, pos)], {pos + 1 &&& 511, put_elem(hist, pos, x)}}
  end

  @spec fir_hw(stream(s16)) :: stream(s32)
  definstance fir_hw(xs) do
    xs |> transform({0, block_ram(Tuple.duplicate(0, 8))}, &fir/2)
  end

  @spec last4_hw(stream(u8)) :: stream(u8)
  definstance last4_hw(xs) do
    xs |> transform(block_ram(Tuple.duplicate(0, 4)), &last4/2)
  end

  @spec line_hw(stream(s16)) :: stream(s16)
  definstance line_hw(xs) do
    xs |> transform({0, Tuple.duplicate(0, 512)}, &line/2)
  end

  def start do
    parent = self()
    :erlang.spawn_opt(fn -> checks(); send(parent, :done) end, [{:atomvm_heap_growth, :fibonacci}])

    receive do
      :done -> :ok
    end
  end

  def checks do
    :timer.sleep(50)

    {_, st} =
      :lists.foldl(fn xs, {_, st} ->
        {want, st} = run(&fir/2, xs, st)
        got = fir_hw(xs)
        check("fir: #{length(xs)} samples as the function", got == want)
        {got, st}
      end, {[], {0, Tuple.duplicate(0, 8)}}, [[1, 2, 3], [-4, 500, -32768, 32767, 7, 8, 9], for(i <- 1..20, do: i * 1000 - 9000)])

    _ = st
    xs = [1, 6, 11, 200, 3]
    {want, h} = run(&last4/2, xs, Tuple.duplicate(0, 4))
    check("last4: the whole state a memory", last4_hw(xs) == want)
    # (3 reads what the first call left)
    {want, _} = run(&last4/2, [3, 7, 3], h)
    check("last4: from the state of the call before", last4_hw([3, 7, 3]) == want)
    xs = for i <- 1..600, do: i
    {want, st} = run(&line/2, xs, {0, Tuple.duplicate(0, 512)})
    check("line: 600 samples as the function", line_hw(xs) == want)
    {want, _} = run(&line/2, xs, st)
    check("line: 600 more", line_hw(xs) == want)
    IO.puts("STATE MEMORY #{if :erlang.get(:failed) == :undefined, do: "OK", else: "FAILED"}")
  end

  defp run(f, xs, st) do
    :lists.mapfoldl(fn x, s -> f.(x, s) end, st, xs)
  end

  defp check(what, true), do: IO.puts("ok   #{what}")
  defp check(what, _), do: (:erlang.put(:failed, true); IO.puts("FAIL #{what}"))
end
