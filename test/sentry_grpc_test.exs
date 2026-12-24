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

  test "raises when no service is given" do
    assert_raise RuntimeError, ":service not defined for Sentry.Grpc", fn ->
      Code.eval_string("defmodule NoService do use Sentry.Grpc, [] end")
    end
  end
end
