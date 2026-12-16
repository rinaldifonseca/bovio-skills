# Code Documentation Guidelines

Code documentation is required for all modules and public functions.

Follow the [Elixir documentation guidelines][1] and use the available
[ExDoc][2] features, even if you are not going to publish
the documentation. Language servers from editors commonly uses the documentation for real-time
display and code navigation.

## Description

Add a clear description for the module/function focusing more on the "what" and less on the "how".
Write documentation for the consumers of the module/function, where they can easily understand and
use the module/function even out of the context when the module/function was created. Remember
that this consumer can be yourself in the future.

## Examples

The documentation of the functions should have code examples, with runnable
[doctests](test-guidelines.md#doctests) or not. It is recommended to add at least one "happy path"
example.

In docs and doctests, use `#{inspect(module)}` when referencing any dotted module name
(`MyModule.SubModule`), aliased or not, never the hard-coded name (R12).

```elixir
# Not preferred

defmodule MyModule do

  alias MyModule.SubModule

  @doc """
  Process a `MyModule.SubModule` message.
  """
  @spec process_message(SubModule.message()) :: :ok | :error
  def process_message(message), do: ...
end

# Preferred

defmodule MyModule do

  alias MyModule.SubModule

  @doc """
  Processes a `#{inspect(SubModule)}` message.
  """
  @spec process_message(SubModule.message()) :: :ok | :error
  def process_message(message), do: ...
end
```

Use `#{inspect(__MODULE__)}` when referencing the current module.

```elixir
# Not preferred

defmodule MyModule.SubModule do

  @doc """
  Creates a new `MyModule.SubModule` struct.

  ## Examples

      iex> MyModule.SubModule.new()
      %MyModule.SubModule{}
  """
  @spec new :: t()
  def new, do: ...
end

# Preferred

defmodule MyModule.SubModule do

  @doc """
  Creates a new `#{inspect(__MODULE__)}` struct.

  ## Examples

      iex> #{inspect(__MODULE__)}.new()
      %#{inspect(__MODULE__)}{}

  """
  @spec new :: t()
  def new, do: ...
end
```

In test assertions, write `inspect(Subject)`, not the hard-coded module name.

```elixir
# Not preferred

assert Subject.message(error) == "MyModule.SubModule failed"

# Preferred

assert Subject.message(error) == "#{inspect(Subject)} failed"
```

Add a new empty line after each example in your documentation, including for the last example.

```elixir
# Not preferred

defmodule MyModule do

  @doc """
  Generates the log message in the format `[$level] [$module] $message`.

  ## Examples

      iex> #{inspect(__MODULE__)}.build_log_message(:debug, Enum, "hi")
      "[debug] [Enum] hi"
      iex> #{inspect(__MODULE__)}.build_log_message(:warning, Map, "hey")
      "[warning] [Map] hey"
  """
  @spec build_log_message(atom(), module(), String.t()) :: String.t()
  def build_log_message(level, module, message) do
    ...
  end
end

# Preferred

defmodule MyModule do

  @doc """
  Generates the log message in the format `[$level] [$module] $message`.

  ## Examples

      iex> #{inspect(__MODULE__)}.build_log_message(:debug, Enum, "hi")
      "[debug] [Enum] hi"

      iex> #{inspect(__MODULE__)}.build_log_message(:warning, Map, "hey")
      "[warning] [Map] hey"

  """
  @spec build_log_message(atom(), module(), String.t()) :: String.t()
  def build_log_message(level, module, message) do
    ...
  end
end
```

## Output

Mainly for libraries, it is recommended to generate the documentation locally running `mix docs`
and review it in the documentation pages. Keep in mind the code documentation from libraries is
mostly consumed from the documentation pages and not from the code.

## Style

Wrap code documentation (`@doc`, `@moduledoc` and `@typedoc`) at the line length **98**, not
shorter (R39). It is the same value as the Elixir formatter's [default line length][3]. The same
limit applies to `#` comments. Fill each line close to 98 before you break it: a paragraph wrapped
at 70 takes more lines for the same words.

Align the columns of a Markdown table in `@doc`, `@moduledoc` and `@typedoc`: every `|` on the
same column in every row, and a separator row that fills its columns.

```elixir
# Not preferred

@moduledoc """
| Meal | Covers |
| --- | --- |
| `half_board` | `half_board`, `breakfast`, `dinner` |
| `room_only` | no meal of a plan |
"""

# Preferred

@moduledoc """
| Meal         | Covers                              |
| ------------ | ----------------------------------- |
| `half_board` | `half_board`, `breakfast`, `dinner` |
| `room_only`  | no meal of a plan                   |
"""
```

Code follows the same limit. Keep an expression on one line when it fits in 98 characters: a
`@spec`, a `with` clause, a call, `) == expected` in an assertion, a short `@doc "..."`. A `@spec`
keeps its return type on the `) ::` line. When the spec is too long, break after `::` and keep the
return type whole.

```elixir
# Not preferred

@spec convert_amount(Decimal.t(), String.t(), String.t()) ::
        {:ok, Decimal.t()} | :error

# Preferred

@spec convert_amount(Decimal.t(), String.t(), String.t()) :: {:ok, Decimal.t()} | :error
```

Do not put blank lines between the one-line clauses of one function, or between related calls
that follow each other, such as mock expectations.

[1]: https://hexdocs.pm/elixir/writing-documentation.html "Writing Documentation"
[2]: https://hexdocs.pm/ex_doc/readme.html "ExDoc"
[3]: https://hexdocs.pm/elixir/1.16.0/Code.html#format_string!/2-line-length:~:text=formatting%20the%20document.-,Defaults%20to%2098,-.%20Note%20this%20value "Elixir formatter's default line length"
