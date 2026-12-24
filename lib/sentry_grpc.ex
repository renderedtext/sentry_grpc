defmodule Sentry.Grpc do
  defmodule UncaughtError do
    @moduledoc "Reported to Sentry when a gRPC handler exits or throws."
    defexception [:message]
  end

  defmacro __using__(opts) do
    quote do
      Module.register_attribute(__MODULE__, :sentry_grpc_opts, [])
      Module.put_attribute(__MODULE__, :sentry_grpc_opts, unquote(opts))

      @before_compile Sentry.Grpc
    end
  end

  defmacro __before_compile__(env) do
    mod = env.module

    opts = Module.get_attribute(mod, :sentry_grpc_opts)
    service = Keyword.get(opts, :service)

    if service do
      service.__rpc_calls__()
      |> Enum.map(fn rpc_call ->
        # gRPC 0.8 added a fourth element to these tuples
        fname_snake = rpc_call |> elem(0) |> snake_case()

        quote do
          defoverridable [{unquote(fname_snake), 2}]

          def unquote(fname_snake)(conn, opts) do
            Sentry.Grpc.capture(fn ->
              super(conn, opts)
            end)
          end
        end
      end)
    else
      raise ":service not defined for Sentry.Grpc"
    end
  end

  def snake_case(atom) do
    atom |> Atom.to_string() |> Macro.underscore() |> String.to_atom()
  end

  def capture(fun) do
    fun.()
  rescue
    e in GRPC.RPCError ->
      Kernel.reraise(e, __STACKTRACE__)

    e ->
      Sentry.capture_exception(e, [
        stacktrace: __STACKTRACE__,
        extra: %{extra: []}
      ])

      Kernel.reraise(e, __STACKTRACE__)
  catch
    kind, reason ->
      stacktrace = __STACKTRACE__

      Sentry.capture_exception(
        %UncaughtError{message: describe(kind, reason)},
        stacktrace: stacktrace
      )

      :erlang.raise(kind, reason, stacktrace)
  end

  # Call arguments and thrown values can hold secrets, so they are left out.
  defp describe(:exit, {reason, {mod, fun, args}})
       when is_atom(mod) and is_atom(fun) and is_list(args) do
    "exit: #{describe_reason(reason)} in #{Exception.format_mfa(mod, fun, length(args))}"
  end

  defp describe(:exit, reason), do: "exit: #{describe_reason(reason)}"
  defp describe(:throw, _value), do: "throw"

  defp describe_reason(reason) when is_atom(reason), do: inspect(reason)
  defp describe_reason({reason, _details}) when is_atom(reason), do: inspect(reason)
  defp describe_reason({%{__exception__: true} = e, _stacktrace}), do: inspect(e.__struct__)
  defp describe_reason(_reason), do: "other reason"
end
