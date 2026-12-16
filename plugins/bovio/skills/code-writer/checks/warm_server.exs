defmodule CodeWriter.WarmServer do
  @moduledoc """
  Keeps one Elixir VM of a checkout warm for the code-writer hook. `mix format` and Credo take
  about 0.2s here, against about 3s in a new VM, because the VM, Mix, the project and Credo load
  once. `warm.py` starts it and talks to it.

  Usage, from the checkout: `MIX_ENV=ENV elixir -pa EBIN warm_server.exs SOCKET LOCK IDLE`.

  One request per connection, one JSON line: `{"format": FILE, "args": CREDO_ARGS, "deadline":
  MS}` (`format` is `null` to skip `mix format`, `deadline` is the Unix time in milliseconds when
  the client stops waiting), `{"ping": true}`, `{"stats": true}` or `{"stop": true}`. The reply is
  `ok` and the output, or `fallback` and the reason: then the hook checks in a new VM. The output
  has what a new VM prints on stdout and stderr, because the hook reads both. When Credo stops
  early, as on a config file that does not parse, the reply is `fallback` too: the hook reads the
  exit status of the new VM, which this VM has no way to give.

  - Old code: the socket name has a hash of what this VM loaded (the checks, Credo, this file,
    the mix and formatter files), so a change starts a new VM. The VM loads all of Credo at start,
    so a new build under it changes nothing.
  - Requests at the same time: Credo keeps global state, so the VM runs one request at a time.
    The others wait in the socket queue. A check never starts after its deadline: the client has
    gone to a new VM, and a late `mix format` would change the file under the agent. The deadline
    stops a slow Credo run, but never `mix format`: a kill between the open and the write of the
    file would leave it empty. The client waits 1s more than the deadline, for that format.
  - A changed file and memory: Credo caches each file by a hash of its content, forever. Each
    request starts the Credo application again, which empties the cache, and runs in its own
    process, which takes down the processes Credo links to it when it exits.
  - The VM stops after IDLE seconds without a check that gave a result, or when its socket or
    checkout is gone. A ping, an empty connection or a fallback does not count, so other clients
    that count the running VMs, or a VM that only falls back, do not keep it up.
  """

  @enforce_keys ~w(idle inode last_request listen project socket)a
  # A Credo restart and `mix format` take some milliseconds. After this, they are stuck.
  @format_timeout 30_000
  @read_timeout 5_000
  @request_timeout 20_000
  @tick 60_000

  defstruct @enforce_keys

  @typep state :: %__MODULE__{
           idle: pos_integer(),
           inode: non_neg_integer(),
           last_request: integer(),
           listen: :gen_tcp.socket(),
           project: String.t(),
           socket: String.t()
         }

  @doc """
  Loads the project, listens on the socket and serves requests until it stops.
  """
  @spec main([String.t()]) :: no_return()
  def main([socket, lock, idle]) do
    load_project()
    listen = listen(socket)
    File.rmdir(lock)
    log("started #{socket}")

    loop(%__MODULE__{
      idle: String.to_integer(idle) * 1000,
      inode: inode(socket),
      last_request: now(),
      listen: listen,
      project: File.cwd!(),
      socket: socket
    })
  end

  # The same as `mix do loadpaths --no-deps-check`, which the hook runs in a new VM.
  @spec load_project() :: :ok
  defp load_project do
    Mix.start()
    Code.compile_file("mix.exs")
    Mix.Task.run("loadpaths", ~w(--no-deps-check))
    :ok = Application.ensure_loaded(:credo)

    :ok =
      :credo
      |> Application.spec(:modules)
      |> Code.ensure_all_loaded()

    # Each request stops the Credo application, and Logger would note each stop in the log.
    Logger.configure(level: :warning)

    {:ok, _apps} = Application.ensure_all_started(:credo)
    :ok
  end

  @spec listen(String.t()) :: :gen_tcp.socket()
  defp listen(socket) do
    case request(socket, %{ping: true}) do
      {:ok, "ok\n"} -> halt("another VM serves #{socket}")
      _no_server -> File.rm(socket)
    end

    # With `packet: :line`, a line longer than `buffer` comes in parts. A request lists the files.
    {:ok, listen} =
      :gen_tcp.listen(0, [
        :binary,
        active: false,
        backlog: 64,
        buffer: 1_048_576,
        ifaddr: {:local, socket},
        packet: :line
      ])

    listen
  end

  @spec request(String.t(), map()) :: {:ok, binary()} | {:error, term()}
  defp request(socket, payload) do
    with {:ok, conn} <- :gen_tcp.connect({:local, socket}, 0, [:binary, active: false], 1_000),
         :ok <- :gen_tcp.send(conn, [Jason.encode!(payload), "\n"]) do
      reply = :gen_tcp.recv(conn, 0, 1_000)
      :gen_tcp.close(conn)
      reply
    end
  end

  @spec loop(state()) :: no_return()
  defp loop(state) do
    case :gen_tcp.accept(state.listen, min(@tick, state.idle)) do
      {:ok, conn} ->
        state
        |> serve(conn)
        |> check_alive()
        |> loop()

      {:error, :timeout} ->
        state
        |> check_alive()
        |> loop()
    end
  end

  @spec serve(state(), :gen_tcp.socket()) :: state()
  defp serve(%__MODULE__{} = state, conn) do
    {next, reply} =
      conn
      |> :gen_tcp.recv(0, @read_timeout)
      |> maybe_decode()
      |> answer()

    :gen_tcp.send(conn, reply)
    :gen_tcp.close(conn)

    case next do
      :checked -> %{state | last_request: now()}
      :continue -> state
      :stop -> stop(state, "stop request")
    end
  end

  @spec maybe_decode({:ok, binary()} | {:error, term()}) :: {:ok, term()} | {:error, term()}
  defp maybe_decode({:ok, line}), do: Jason.decode(line)
  defp maybe_decode({:error, _reason} = error), do: error

  @spec answer({:ok, term()} | {:error, term()}) :: {:checked | :continue | :stop, iodata()}
  defp answer({:ok, %{"args" => _args, "format" => _format} = request}), do: check(request)
  defp answer({:ok, %{"ping" => true}}), do: {:continue, "ok\n"}
  defp answer({:ok, %{"stats" => true}}), do: {:continue, ["ok\n", stats()]}
  defp answer({:ok, %{"stop" => true}}), do: {:stop, "ok\n"}
  defp answer(other), do: {:continue, "fallback bad request #{inspect(other)}\n"}

  @spec stats() :: String.t()
  defp stats do
    Jason.encode!(%{memory: :erlang.memory(:total), processes: length(Process.list())})
  end

  @spec check(map()) :: {:checked | :continue, iodata()}
  defp check(%{"args" => args, "format" => format} = request) do
    deadline = Map.get(request, "deadline", System.os_time(:millisecond) + @request_timeout)
    check_before(deadline, deadline - System.os_time(:millisecond), format, args)
  end

  # stdout and stderr both go to one device, in the order they are written, as with `2>&1`.
  @spec check_before(integer(), integer(), String.t() | nil, [String.t()]) ::
          {:checked | :continue, iodata()}
  defp check_before(_deadline, time_left, _format, _args) when time_left <= 0,
    do: {:continue, "fallback late\n"}

  defp check_before(deadline, _time_left, format, args) do
    {:ok, device} = StringIO.open("")
    standard_error = Process.whereis(:standard_error)
    register_standard_error(device)
    result = run_check(format, args, device, deadline)
    register_standard_error(standard_error)
    {_input, output} = StringIO.contents(device)
    StringIO.close(device)
    reply(result, output)
  end

  @spec register_standard_error(pid()) :: true
  defp register_standard_error(pid) do
    Process.unregister(:standard_error)
    Process.register(pid, :standard_error)
  end

  # The check runs in its own process. It exits with `:shutdown`, so the processes that Credo
  # linked to it stop too. The deadline only stops the Credo run, after `mix format`.
  @spec run_check(String.t() | nil, [String.t()], pid(), integer()) :: :ok | {:error, term()}
  defp run_check(format, args, device, deadline) do
    parent = self()

    {pid, monitor} =
      spawn_monitor(fn ->
        restart_credo(device)
        format_file(format)
        send(parent, {:formatted, self()})

        args
        |> Credo.run()
        |> ensure_finished!()

        send(parent, {:checked, self()})
        exit(:shutdown)
      end)

    result =
      with :ok <- wait_for(:formatted, pid, monitor, @format_timeout),
           do: wait_for(:checked, pid, monitor, deadline - System.os_time(:millisecond))

    Process.demonitor(monitor, ~w(flush)a)
    result
  end

  # After a kill, it waits for the process to end, so it writes nothing more to the device.
  @spec wait_for(:checked | :formatted, pid(), reference(), integer()) :: :ok | {:error, term()}
  defp wait_for(step, pid, monitor, timeout) do
    receive do
      {^step, ^pid} ->
        :ok

      {:DOWN, ^monitor, :process, ^pid, reason} ->
        {:error, reason}
    after
      max(timeout, 0) ->
        Process.exit(pid, :kill)
        receive do: ({:DOWN, ^monitor, :process, ^pid, _reason} -> {:error, {:late, step}})
    end
  end

  # Credo exits with 1 to 31 for findings, one bit per category, and with 128 or more when it
  # stopped before it checked the files.
  @spec ensure_finished!(Credo.Execution.t()) :: :ok
  defp ensure_finished!(exec) do
    case Credo.Execution.get_exit_status(exec) do
      exit_status when exit_status >= 128 -> exit({:credo_stopped, exit_status})
      _exit_status -> :ok
    end
  end

  @spec reply(:ok | {:error, term()}, String.t()) :: {:checked | :continue, iodata()}
  defp reply(result, output) when result == :ok, do: {:checked, ["ok\n", output]}
  defp reply({:error, reason}, _output), do: {:continue, "fallback #{inspect(reason)}\n"}

  # Credo prints through its Shell process, so the Shell writes to the request's device too. A
  # check that crashed in the middle of a restart leaves Credo stopped, and then the stop fails.
  @spec restart_credo(pid()) :: true
  defp restart_credo(device) do
    _result = Application.stop(:credo)
    {:ok, _apps} = Application.ensure_all_started(:credo)
    Process.group_leader(self(), device)

    Credo.CLI.Output.Shell
    |> Process.whereis()
    |> Process.group_leader(device)
  end

  @spec format_file(String.t() | nil) :: :ok
  defp format_file(nil), do: :ok

  defp format_file(file) do
    Mix.Task.rerun("format", [file])
    :ok
  end

  @spec check_alive(state()) :: state()
  defp check_alive(state) do
    case stop_reason(state) do
      nil -> state
      reason -> stop(state, reason)
    end
  end

  @spec stop_reason(state()) :: String.t() | nil
  defp stop_reason(state) do
    cond do
      inode(state.socket) != state.inode -> "socket gone"
      not File.dir?(state.project) -> "checkout gone"
      now() - state.last_request >= state.idle -> "idle"
      true -> nil
    end
  end

  @spec stop(state(), String.t()) :: no_return()
  defp stop(state, reason) do
    :gen_tcp.close(state.listen)
    if inode(state.socket) == state.inode, do: File.rm(state.socket)
    halt("stopped #{state.socket}: #{reason}")
  end

  @spec halt(String.t()) :: no_return()
  defp halt(message) do
    log(message)
    System.halt(0)
  end

  @spec inode(String.t()) :: non_neg_integer() | nil
  defp inode(path) do
    case File.lstat(path) do
      {:ok, %File.Stat{inode: inode}} -> inode
      {:error, _reason} -> nil
    end
  end

  @spec log(String.t()) :: :ok
  defp log(message), do: IO.puts("#{DateTime.utc_now()} warm_server #{System.pid()} #{message}")

  @spec now() :: integer()
  defp now, do: System.monotonic_time(:millisecond)
end

CodeWriter.WarmServer.main(System.argv())
