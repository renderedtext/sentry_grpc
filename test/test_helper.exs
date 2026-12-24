# The library has no dependencies: the services bring gRPC and Sentry.
defmodule GRPC.RPCError do
  defexception [:status, :message]
end

defmodule Sentry do
  def capture_exception(%{__exception__: true} = exception, opts),
    do: send(self(), {:captured, exception, opts})
end

ExUnit.start()
