defmodule StreamFnDemo do
  @moduledoc """
  A chain with a name: the same stream function on the CPU, over a list, and in the FPGA, as an instance using it twice; the
  results compared. On the CPU it is Elixir's lazy `Stream`, which the board's AtomVM does not have, so the expected
  results are computed on the host when it compiles (StreamFnDemo.Expected). `STREAM FN OK` at the end.
  """
  use EHLS
  import EHLS.Stream
  import Bitwise

  @spec running(s16, s32) :: {[s32], s32}
  def running(x, s) do
    {[signed(s + x, 32)], signed(s + x, 32)}
  end

  @spec avg(tuple(s16, 2)) :: s17
  def avg(w) do
    elem(w, 0) + elem(w, 1)
  end

  @spec low(s32) :: s16
  def low(x) do
    signed(x, 16)
  end

  @spec wide(s17) :: s16
  def wide(x) do
    x >>> 1
  end

  @spec smooth(stream(s16)) :: stream(s16)
  def smooth(x) do
    x |> chunk_every(2, 2, :discard) |> map(&avg/1) |> map(&wide/1)
  end

  @spec chain(stream(s16)) :: stream(s32)
  def chain(x) do
    x |> smooth() |> smooth() |> transform(0, &running/2)
  end

  @spec chain_hw(stream(s16)) :: stream(s32)
  definstance chain_hw(samples) do
    samples |> chain()
  end

  def samples, do: for(i <- 1..1024, do: rem(i * 7919, 4096) - 2048)

  def start do
    parent = self()
    :erlang.spawn_opt(fn -> checks(); send(parent, :done) end, [{:atomvm_heap_growth, :fibonacci}])
    receive do
      :done -> :ok
    end
  end

  defp checks do
    :timer.sleep(50)
    in_list = samples()
    expected = StreamFnDemo.Expected.list()
    input = EHLS.Check.to_binary(in_list, 2)
    chain_hw(:stop)
    chain_hw(:start)
    output = chain_hw(input)
    got = for <<w::little-signed-32 <- output>>, do: w
    check("#{length(in_list)} samples in, #{length(got)} out: a quarter", length(got) == 256)
    check("the circuit agrees with the function on the CPU", got == expected)
    chain_hw(:stop)
    chain_hw(:start)
    {a, b} = :erlang.split_binary(input, 1024)
    in_two = chain_hw(a) <> chain_hw(b)
    check("in two calls too, the state going on", in_two == output)
    IO.puts("STREAM FN #{if :erlang.get(:failed) == :undefined, do: "OK", else: "FAILED"}")
  end

  defp check(label, true), do: IO.puts("ok   #{label}")

  defp check(label, _) do
    :erlang.put(:failed, true)
    IO.puts("FAIL #{label}")
  end
end

defmodule StreamFnDemo.Expected do
  @moduledoc "What StreamFnDemo.chain/1 gives for its samples, computed on the host at compile time."
  @list StreamFnDemo.samples() |> StreamFnDemo.chain() |> Enum.to_list()

  def list, do: @list
end
