defmodule Agent.Server do
  @moduledoc false
  # The process of Elixir's Agent for AtomVM (build_ex.sh). Elixir's own one calls Process.put/2 and :logger, which AtomVM has not;
  # the calls are those Agent makes: a function, or {module, name, arguments}.
  use GenServer

  @impl true
  def init(fun) do
    # (as Elixir's: EHLS.Memory knows an agent's process by it)
    :erlang.put(:"$initial_call", with({m, f, a} <- fun, do: {m, f, length(a)}))
    {:ok, run(fun, [])}
  end

  @impl true
  def handle_call({:get, fun}, _from, state), do: {:reply, run(fun, [state]), state}
  def handle_call({:update, fun}, _from, state), do: {:reply, :ok, run(fun, [state])}

  def handle_call({:get_and_update, fun}, _from, state) do
    case run(fun, [state]) do
      {reply, state} -> {:reply, reply, state}
      other -> {:stop, {:bad_return_value, other}, state}
    end
  end

  @impl true
  def handle_cast({:cast, fun}, state), do: {:noreply, run(fun, [state])}

  @impl true
  def handle_info(_message, state), do: {:noreply, state}

  defp run({m, f, a}, extra), do: apply(m, f, extra ++ a)
  defp run(fun, extra), do: apply(fun, extra)
end
