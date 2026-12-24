defmodule Sentry.GrpcTest do
  use ExUnit.Case

  defmodule OldService do
    def __rpc_calls__, do: [{:SayHello, {Request, false}, {Reply, false}}]
  end

  defmodule NewService do
    def __rpc_calls__, do: [{:SayHello, {Request, false}, {Reply, false}, %{}}]
  end

  defmodule OldServer do
    use Sentry.Grpc, service: OldService
    def say_hello(fun, _stream), do: fun.()
  end

  defmodule NewServer do
    use Sentry.Grpc, service: NewService
    def say_hello(fun, _stream), do: fun.()
  end

  for server <- [OldServer, NewServer] do
    describe "#{inspect(server)}" do
      @server server

      test "returns the reply and reports nothing" do
        assert @server.say_hello(fn -> :reply end, nil) == :reply
        refute_received {:captured, _, _}
      end

      test "reports an exception and raises it again" do
        assert_raise ArgumentError, "oops", fn ->
          @server.say_hello(fn -> raise ArgumentError, "oops" end, nil)
        end

        assert_received {:captured, %ArgumentError{message: "oops"}, opts}
        assert [_ | _] = opts[:stacktrace]
      end

      test "raises a gRPC error again without reporting it" do
        assert_raise GRPC.RPCError, fn ->
          @server.say_hello(fn -> raise GRPC.RPCError, status: 5, message: "not found" end, nil)
        end

        refute_received {:captured, _, _}
      end
    end
  end

  describe "capture/1" do
    test "reports a throw without its value and passes it on" do
      assert catch_throw(Sentry.Grpc.capture(fn -> throw("s3cret") end)) == "s3cret"

      assert_received {:captured, %Sentry.Grpc.UncaughtError{message: "throw"}, opts}
      assert [_ | _] = opts[:stacktrace]
    end

    test "reports a call timeout without the call's arguments and passes it on" do
      {:ok, pid} = Agent.start_link(fn -> nil end)
      :sys.suspend(pid)

      assert {:timeout, {GenServer, :call, [^pid, "s3cret", 1]}} =
               catch_exit(Sentry.Grpc.capture(fn -> GenServer.call(pid, "s3cret", 1) end))

      assert_received {:captured, %Sentry.Grpc.UncaughtError{message: message}, _}
      assert message == "exit: :timeout in GenServer.call/3"
    end

    test "names the reason of other exits without their details" do
      for {reason, message} <- [
            {:shutdown, "exit: :shutdown"},
            {{:shutdown, "s3cret"}, "exit: :shutdown"},
            {{%ArgumentError{message: "s3cret"}, []}, "exit: ArgumentError"},
            {{{%ArgumentError{message: "s3cret"}, []}, {GenServer, :call, [1, 2, 3]}},
             "exit: ArgumentError in GenServer.call/3"},
            {%{password: "s3cret"}, "exit: other reason"}
          ] do
        assert catch_exit(Sentry.Grpc.capture(fn -> exit(reason) end)) == reason
        assert_received {:captured, %Sentry.Grpc.UncaughtError{message: ^message}, _}
      end
    end
  end

  test "raises when no service is given" do
    assert_raise RuntimeError, ":service not defined for Sentry.Grpc", fn ->
      Code.eval_string("defmodule NoService do use Sentry.Grpc, [] end")
    end
  end
end
