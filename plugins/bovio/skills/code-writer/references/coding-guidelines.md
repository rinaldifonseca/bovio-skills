# Coding Guidelines

## Code Style

Use the [Elixir formatter][1] with the default configuration, together with the [Credo style
guide][2] in strict mode.

### Order of Module Attributes and Directives

Follow [this Elixir style guide][3] for ordering module attributes and directives like
`@moduledoc`, `use`, `import`, `alias`, `@module_attribute` and `@type` inside a module.

Private statements should follow the same rule as the public ones, e.g. `typep` should be ordered
the same way as `type`. If both exists, public and private (more commonly with functions), the
public ones should be put above the private ones.

Each group should be sorted alphabetically.

An example:

```elixir
defmodule MyModule do
  @moduledoc """
  An example module.
  """

  @behaviour MyBehaviour

  use GenServer

  import Something
  import SomethingElse

  require Integer

  alias My.Long.Module.Name
  alias My.Other.Module.Example

  @module_attribute :foo
  @other_attribute 100

  @type params :: [{binary(), binary()}]

  @doc """
  Determines when a term is `:ok`. Allowed in guards.
  """
  defguard is_ok(term) when term == :ok

  @impl MyBehaviour
  def init(state), do: {:ok, state}

  # Define other functions here.
end
```

Sort the keys of maps, keyword lists and structs in alphabetical order (R16). The same holds for
logger metadata, HTTP headers (also the header tables in docs), config and profile entries, lists
of modules or values, `Map.pop` sequences in factories, and independent pipeline steps (`put_*`).

```elixir
# Not preferred

%{name: "John", age: 10} = user

# Preferred

%{age: 10, name: "John"} = user
```

```elixir
# Not preferred

date = %Date{year: year, month: 1, day: 1}

# Preferred

date = %Date{day: 1, month: 1, year: year}
```

```elixir
# Not preferred

def year_and_month(%Date{year: year, month: month}), do: {year, month}

# Preferred

def year_and_month(%Date{month: month, year: year}), do: {year, month}
```

Keys should also be ordered for fields in macros, such as in `Ecto.Schema`, `Ecto.Migration`, and
`TypedStruct`.

```elixir
# Not preferred

defmodule MyModule.User do
  use Ecto.Schema

  alias MyModule.Company
  alias MyModule.Friend

  schema "users" do
    field :first_name
    field :last_name

    field :age, :integer

    belongs_to :company, Company

    has_many :friends, Friend

    timestamps()
  end
end

# Preferred

defmodule MyModule.User do
  use Ecto.Schema

  alias MyModule.Company
  alias MyModule.Friend

  schema "users" do
    field :age, :integer
    belongs_to :company, Company
    field :first_name
    has_many :friends, Friend
    field :last_name

    timestamps()
  end
end
```

```elixir
# Not preferred

defmodule MyModule.Migrations.CreateUsersTable do
  use Ecto.Migration

  def change do
    create table("users") do
      add :first_name, :string
      add :last_name, :string

      add :age, :integer

      add :company, references("companies"), null: false

      timestamps()
    end
  end
end

# Preferred

defmodule MyModule.Migrations.CreateUsersTable do
  use Ecto.Migration

  def change do
    create table("users") do
      add :age, :integer
      add :company, references("companies"), null: false
      add :first_name, :string
      add :last_name, :string

      timestamps()
    end
  end
end
```

```elixir
# Not preferred

defmodule MyModule.User do
  use TypedStruct

  alias MyModule.Company
  alias MyModule.Friend

  typedstruct do
    @typedoc "A user."

    field :first_name, String.t()
    field :last_name, String.t()

    field :age, non_neg_integer()

    field :company, Company.t()

    field :friends, [Friend.t()]

    field :inserted_at, NaiveDateTime.t()
    field :updated_at, NaiveDateTime.t()
  end
end

# Preferred

defmodule MyModule.User do
  use TypedStruct

  alias MyModule.Company
  alias MyModule.Friend

  typedstruct do
    @typedoc "A user."

    field :age, non_neg_integer()
    field :company, Company.t()
    field :first_name, String.t()
    field :friends, [Friend.t()]
    field :inserted_at, NaiveDateTime.t()
    field :last_name, String.t()
    field :updated_at, NaiveDateTime.t()
  end
end
```

As a rule of thumb, always sort keys and values. When the order matters, keep it and say so in a
comment (`review-rules.md` R08).

```elixir
# Not preferred

defmodule MyModule do
  @spec valid_tag?(atom()) :: boolean()
  def valid_tag?(tag), do: tag in ~w(action horror adventure comedy drama)a
end

# Preferred

defmodule MyModule do
  @spec valid_tag?(atom()) :: boolean()
  def valid_tag?(tag), do: tag in ~w(action adventure comedy drama horror)a
end
```

```elixir
# Not preferred: independent pipeline steps out of order

|> put_field(:customer_ip, params, "customer_ip")
|> put_field(:customer_user_agent, params, "customer_user_agent")
|> put_field(:customer_country_code, params, "customer_country_code")

# Preferred

|> put_field(:customer_country_code, params, "customer_country_code")
|> put_field(:customer_ip, params, "customer_ip")
|> put_field(:customer_user_agent, params, "customer_user_agent")
```

### Modules

Define only one module per `alias`, `require`, `use`, or `import`:

```elixir
# Not preferred

alias Module.{Bar, Foo}

# Preferred

alias Module.Bar
alias Module.Foo
```

As [Credo][12] suggests, it is a straight-forward approach that also allows easy modification
of module paths across the codebase.

Do not use aliased module to `alias`, `require`, `use`, or `import` another module. Alias the
parent and write `Parent.Child` in the code (R18):

```elixir
# Not preferred

alias Module.Parent
alias Parent.Child

# Preferred

alias Module.Parent

Parent.Child.run()
```

When the parent is already aliased, do not also alias its child. Write `Parent.Child` where you
call it, so the call shows which part of the system the module belongs to:

```elixir
# Not preferred

alias BoFH.Core.Offer.SimilarOffers
alias BoFH.Core.Offer.SimilarOffers.PriceConverter

PriceConverter.convert(price)

# Preferred

alias BoFH.Core.Offer.SimilarOffers

SimilarOffers.PriceConverter.convert(price)
```

Alias at the namespace that names the layer (R18):

- For another umbrella app, alias only its root (`alias BoFH.Entity`, `alias BoFH.Providers`,
  `alias BoFH.Common`) and write `Entity.Booking`, `Providers.Params.Booking`, `Common.Logger`.
- Inside an app, alias the sub-namespace (`alias BoFH.Core.Data`) and write
  `Data.Booking.fetch/1`. Never write `Core.Data.Booking`, a bare `BrandConfig` or
  `alias BoFH.Core`.
- When a leaf name alone looks like a module of another app, keep its parent
  (`Decorator.BookingRetrieveResponse`, `SimilarOffers.PriceConverter`).
- Do not rename a module with `as:`, except `as: Subject` in tests. Call factories through
  `Factory.X`.

```elixir
# Not preferred

alias BoFH.Entity.Booking

Core.Data.Booking.fetch(booking_id)

# Preferred

alias BoFH.Core.Data
alias BoFH.Entity

# Returns {:ok, %Entity.Booking{}}.
Data.Booking.fetch(booking_id)
```

### Implementing Behaviour Callbacks

When implementing behaviour callbacks, `@impl true` indicates that a function implements a
callback, but a more explicit way is to use the actual behaviour being implemented, for example
`@impl MyBehaviour`.

This not only improves readability, but adds extra validation in cases where multiple behaviours
are implemented in a single module.

```elixir
defmodule MyBehaviour do
  ...

  @callback my_function(input :: String.t()) :: :ok | :error
end

# Not preferred

defmodule MyModule do
  ...

  @behaviour MyBehaviour

  @impl true
  def my_function(input) do
    ...
  end
end

# Preferred

defmodule MyModule do
  ...

  @behaviour MyBehaviour

  @impl MyBehaviour
  def my_function(input) do
    ...
  end
end
```

### Creating Lists of Fixed Values

Use sigils when creating lists of fixed values: `~w()a` for a list of atoms and `~w()` for a list
of strings, also for a list of one item (`~w(required)a`) (R43). Break a long list into one item
per line.

```elixir
# Not preferred

@allowed_values ["a", "b", "c"]

@optional_fields [:notes]

@required_fields [:author, :description, :title]

# Preferred

@allowed_values ~w(a b c)

@optional_fields ~w(notes)a

@required_fields ~w(author description title)a
```

```elixir
# Preferred, when the list does not fit in one line

@required_fields ~w(
  booking_id
  chargeable_currency_code
  customer_country_code
  provider_booking_id
  provider_code
)a
```

See more details in the [Elixir Sigils documentation][4].

### Single Line Functions

When the body is one short expression, use the `, do:` notation (R40).

```elixir
# Not preferred

@spec my_function(integer()) :: String.t()
def my_function(number) do
  to_string(number)
end

# Preferred

@spec my_function(integer()) :: String.t()
def my_function(number), do: to_string(number)
```

Note that a single command or statement not necessarily has a single line. If a single command or
statement has more than one line, prefer to use the regular `do...end` notation.

```elixir
# Not preferred

def my_function(params),
  do: %{
    amount: parse_amount(params),
    inserted_at: NaiveDateTime.utc_now(),
    status: :ready
  }

# Preferred

def my_function(params) do
  %{
    amount: parse_amount(params),
    inserted_at: NaiveDateTime.utc_now(),
    status: :ready
  }
end
```

Write a simple function as one direct expression, not with `then/2`. Omit the empty parentheses in
the definition of a zero-arity function.

```elixir
# Not preferred

def default_currency_code(), do: "EUR"

def to_result(booking), do: booking |> build_response() |> then(&{:ok, &1})

# Preferred

def default_currency_code, do: "EUR"

def to_result(booking), do: {:ok, build_response(booking)}
```

A body where a call is the first argument of another call is a pipe with one call per line (see
"Nested Calls" and `review-rules.md` R42), so it takes `do ... end`.

```elixir
# Not preferred

def log(cause, metadata), do: Common.Logger.error(message(cause), metadata)

# Preferred

def log(cause, metadata) do
  cause
  |> message()
  |> Common.Logger.error(metadata)
end
```

### Pipe Operator

#### Nested Calls

Keep an expression on one line when it fits in 98 characters (`documentation-guidelines.md`,
"Style", R39). When a call is the first argument of another call, write a pipe instead:
`f(g(x), y)` becomes `x |> g() |> f(y)`. Put each call of a pipe on its own line, also when the
pipe fits on one line, and start it with the bare first value.

```elixir
# Not preferred

formatted_method = String.upcase(to_string(method))

formatted_method = method |> to_string() |> String.upcase()

# Preferred

formatted_method =
  method
  |> to_string()
  |> String.upcase()
```

#### Single Pipe Operator

Do not use a single pipe operator. Call the function directly. When the call does not fit in one
line, put each argument on its own line, even when the first argument is a map literal.

```elixir
# Not preferred

retrieve_config()
|> Config.put(:env, :test)

# Preferred

Config.put(retrieve_config(), :env, :test)
```

```elixir
# Not preferred

user_data =
  %{
    companies: build_companies(params),
    posts: build_posts(params),
    tags: build_tags(params)
  }
  |> Map.merge(fetch_user_data!(user_id))

# Preferred

user_data =
  Map.merge(
    %{
      companies: build_companies(params),
      posts: build_posts(params),
      tags: build_tags(params)
    },
    fetch_user_data!(user_id)
  )

```

### Literal Values

When a module exports some literal values that will only be used by other modules, prefer to
define the literal inside the functions instead of using module attributes.

```elixir
# Not preferred

defmodule MyModule do
  ...

  @allowed_languages ~w(en-US nl-NL pt-BR)
  @provider_code "EPS"

  @doc "Returns the languages the provider accepts."
  @spec allowed_languages :: [String.t()]
  def allowed_languages, do: @allowed_languages

  @doc "Returns the provider code."
  @spec provider_code :: String.t()
  def provider_code, do: @provider_code
end

# Preferred

defmodule MyModule do
  ...

  @doc "Returns the languages the provider accepts."
  @spec allowed_languages :: [String.t()]
  def allowed_languages, do: ~w(en-US nl-NL pt-BR)

  @doc "Returns the provider code."
  @spec provider_code :: String.t()
  def provider_code, do: "EPS"
end
```

Both implementations have the same memory allocation, since the function implementation will only
pass a reference to the value every time that it is called, not a copy of the value.

But if a constant value is used more than once inside the module, for example in several
[guards][5], then use the module attribute implementation. A value used only once is written
inline (`review-rules.md` R42).

```elixir
defmodule MyModule do
  @allowed_languages ~w(en-US nl-NL pt-BR)

  def do_something(language) when language in @allowed_languages,
    do: String.downcase(language)

  def supported_language?(language) when language in @allowed_languages, do: true
  def supported_language?(_language), do: false
end
```

If there is a function with literals inside another function, be aware this will slightly impact
the performance, since it will allocate memory for both functions. In this case, prefer to define
the literals in a module attribute.

```elixir
# Not preferred

defmodule MyModule do
  @doc "Returns the numbers."
  @spec numbers :: [pos_integer()]
  def numbers, do: [1, 2, 3]

  @doc "Returns the sum of the numbers."
  @spec sum :: pos_integer()
  def sum, do: Enum.sum(numbers())
end

# Preferred

defmodule MyModule do
  @numbers [1, 2, 3]

  @doc "Returns the numbers."
  @spec numbers :: [pos_integer()]
  def numbers, do: @numbers

  @doc "Returns the sum of the numbers."
  @spec sum :: pos_integer()
  def sum, do: Enum.sum(@numbers)
end
```

## Naming Conventions

Use descriptive names for modules and variables that represent the purpose of the module or
variable.

One, two, three letter names or abbreviations are not welcome. Spell names out: `accumulator`,
not `acc`; `merchant_of_record`, not `mor`; `country_code`, not `cc` (R21). Never expose an
internal abbreviation in the public API (`mid` for the booking flow metadata ID): name the field
after its intent.

For example, a variable to be used as a "provider code":

```elixir
# Not preferred

defmodule MyModule do
  ...

  def my_function(param) do
    cc = fetch_company_code(param)
    ...
  end
end

# Preferred

defmodule MyModule do
  ...

  def my_function(param) do
    company_code = fetch_company_code(param)
    ...
  end
end
```

A variable that holds one variant of a family of structs has the variant in its name:
`confirmed_decision` for `Decision.Confirmed`, not `decision` (`review-rules.md` R19).

Unused variables, normally function parameters, still have a name: an underscored name
(`_error_details`), not a bare `_` or an anonymous struct pattern (`_total_price`, not
`%Decimal{}`) (R21). The fallback clause of R13 is the exception: it matches `%Struct{}` (see
"Receiving Structs as Function Parameters").

```elixir
# Not preferred

defmodule MyModule do
  ...

  def calculate_something(value, rule, country_weight), do: ...
  def calculate_something(value, rule, _), do: ...
end

# Preferred

defmodule MyModule do
  ...

  def calculate_something(value, rule, country_weight), do: ...
  def calculate_something(value, rule, _country_weight), do: ...
end
```

```elixir
# Not preferred: the `{:error, ...}` tuple selects this clause, so it is not a fallback clause

def maybe_log_booking_substitution({:error, %Booking.Check.Pipeline{}}, %OfferMetadata{}),
  do: :ok

# Preferred

def maybe_log_booking_substitution({:error, %Booking.Check.Pipeline{}}, _offer_metadata),
  do: :ok
```

Functions performing some action start with an imperative verb and its object (R20). Name them
after the intent and the domain data, not `fetch_pair` or `get`. The object is the entity the
function acts on: a function that inserts a booking is not `insert_partner/1`.

Examples:

- `build_error`
- `capture_context`, not `capture`
- `fetch_bookings`
- `handle_response`

Rename a function when the change alters what it does: `claim` becomes `initialize` when it now
sets `:held_assignment_initialized`.

Transformation functions in general should use the prefixes `to_` and `from_`. Name a conversion
`to_<target>` (`to_json_safe`, not `json_safe`), without repeating the source that the module
already gives. Prefix every function that returns a struct of another app with that app (R20):
`to_providers_booking_params`, and `to_providers_price`, not `to_retail_currency_price`, for a
`Providers.Response.Price`.

Examples:

- `to_company_response`
- `from_user_request`

Functions returning stored data or configuration in general should use a substantive that
represents the data. A function that computes a value from its input is an action too, and starts
with a verb: `calculate_total_excluding_local_vat`, not `total_excluding_local_vat`. The same goes
for `calculate_refund`, `find_applicable_penalty` and `select_penalty_or_price`: do not use names
that describe what they return.

Examples:

- `default_currency_code`
- `payment_options`

Predicate functions are suffixed with `?` and do not use a verb prefix. Name a predicate after the
noun it describes (`held_booking_token?`).

For example, given a function that returns a boolean value indicating if an offer is refundable or
not:

```elixir
# Not preferred

defmodule MyModule do
  @spec is_action_horror_movie?(Movie.t()) :: boolean()
  def is_action_horror_movie?(%Movie{genre: :action, sub_genre: :horror}), do: true
  def is_action_horror_movie?(%Movie{}), do: false
end

# Preferred

defmodule MyModule do
  @spec action_horror_movie?(Movie.t()) :: boolean()
  def action_horror_movie?(%Movie{genre: :action, sub_genre: :horror}), do: true
  def action_horror_movie?(%Movie{}), do: false
end
```

A function that raises ends with `!` (`review-rules.md` R54). Prefix with `maybe_` a function that
may do nothing or return `nil`, that is, a function with a clause that returns `nil` or one of its
arguments unchanged (`maybe_put_source`, `maybe_to_master_room_id`, R20).

Keep the names of sibling functions on one pattern, drop the qualifiers that the module already
gives, and drop the qualifier when a variant becomes the only one.

```elixir
# Not preferred

def to_provider_booking_params(%Params.Booking{} = booking_params), do: ...
defp json_safe(map) when is_map(map) and not is_struct(map), do: ...
defp to_master_room_id(""), do: nil

# Preferred

def to_providers_booking_params(%Params.Booking{} = booking_params), do: ...
defp to_json_safe(map) when is_map(map) and not is_struct(map), do: ...
defp maybe_to_master_room_id(""), do: nil
```

There are more naming situations that are not covered here. Use common sense and try to choose a
readable name which clearly states what the variable, function, or module is for.

Last but not least, always use the [Elixir naming conventions][6].

## Dependency Injection

Call modules directly. In tests, mock a plain module with Mimic through `BoFH.Mock`: add it to
`modules_to_mock` in the app's `test/test_helper.exs`.

Add a behaviour and an `:injections` config key only for a module that talks to an external system
or must change per environment, and mock that one with [Mox][7] in `test/support/mocks.ex`.

Tests `import BoFH.Mock` and `setup :verify_on_exit!`, never Mox or Mimic directly.

Behaviours with a default implementation are declared in the same file of their implementation.
The behaviour defines the name and the default implementation uses the behaviour's name suffixed
by `Impl`.

In the behaviour, a `load/0` function returns the implementation set in the configuration.

An example for a module that calls an external currency rates service:

```elixir
# config/config.exs

config :core, :injections, currency_rates: MyNamespace.CurrencyRatesImpl


# config/test.exs

config :core, :injections, currency_rates: MyNamespace.CurrencyRatesMock


# test/support/mocks.ex

BoFH.Mock.Mocker.setup(:mox, modules_to_mock: [MyNamespace.CurrencyRates])


# lib/currency_rates.ex

defmodule MyNamespace.CurrencyRates do
  ...

  @callback currency_info(currency_code :: String.t(), provider_adapter :: module()) :: t()

  @doc """
  Returns the `#{inspect(__MODULE__)}` implementation for the current environment.
  """
  @spec load :: module()
  def load, do: Application.get_env(:core, :injections)[:currency_rates]
end

defmodule MyNamespace.CurrencyRatesImpl do
  ...

  @behaviour MyNamespace.CurrencyRates

  alias MyNamespace.CurrencyRates

  @impl CurrencyRates
  def currency_info(currency_code, provider_adapter), do: ...
end


# lib/my_module.ex

defmodule MyNamespace.MyModule do
  @moduledoc """
  Reads currency information.
  """

  alias MyNamespace.CurrencyRates

  @currency_rates CurrencyRates.load()

  @doc """
  Returns the currency information of the given currency code.
  """
  @spec currency_info(String.t(), module()) :: CurrencyRates.t()
  def currency_info(currency_code, provider_adapter),
    do: @currency_rates.currency_info(currency_code, provider_adapter)
end
```

## Pattern Matching

### Lookup Tables

Pattern matching is used in preference to [Map][8] when defining lookup tables (from-to modules).
The runtime access to map values via keys could be slower than the functions using pattern
matching.

For example, a module that has a lookup table from provider status codes to generic status codes:

```elixir
# Not preferred

defmodule MyModule do
  ...

  @status_codes %{
    "CF" => :confirmed,
    "CX" => :cancelled
  }

  @spec from_provider_status_code(String.t()) :: :cancelled | :confirmed | :error
  def from_provider_status_code(status_code), do: Map.get(@status_codes, status_code, :error)
end

# Preferred

defmodule MyModule do
  ...

  @spec from_provider_status_code(String.t()) :: :cancelled | :confirmed | :error
  def from_provider_status_code("CF"), do: :confirmed
  def from_provider_status_code("CX"), do: :cancelled
  def from_provider_status_code(_status_code), do: :error
end
```

A lookup function with one argument keeps its literal patterns in the head (R14, see "Conditional
Logic").

### Conditional Logic

Pattern matching is also used in preference to `if`, `else` and `unless` statements to implement
conditions (R14). Prefer multi-clause functions to comparisons in the body: a condition on a
function argument becomes function clauses with a `when` guard. Prefer a private function with one
clause per key to a lookup map read at runtime (see "Lookup Tables"). A simple two-value choice on
a value computed in the body uses the one-line `if condition, do: a, else: b`, and a comparison
takes its positive form: `Decimal.gte?(value, 0)`, not `not Decimal.negative?(value)`
(`review-rules.md` R41). Never nest conditionals (`anti-patterns.md`, item 3).

For example, a function that applies changes to a changeset only if the changeset is valid:

```elixir
# Not preferred

defmodule MyModule do
  ...

  @spec build_result(Ecto.Changeset.t(), map()) :: {:ok, t()} | {:error, keyword(), map()}
  defp build_result(changeset, params) do
    if changeset.valid? do
      {:ok, apply_changes(changeset)}
    else
      {:error, changeset.errors, params}
    end
  end

  ...
end

# Preferred

defmodule MyModule do
  ...

  @spec build_result(Ecto.Changeset.t(), map()) :: {:ok, t()} | {:error, keyword(), map()}
  defp build_result(%Ecto.Changeset{} = changeset, _params) when changeset.valid?,
    do: {:ok, apply_changes(changeset)}

  defp build_result(%Ecto.Changeset{} = changeset, params),
    do: {:error, changeset.errors, params}

  ...
end
```

Write the clauses and their guards this way (R14):

- In a head, match only what selects the clause, and keep all the conditions of a clause in one
  place.
- In a function with two or more arguments, put value conditions (`nil`, atoms, equality between
  arguments) in a `when` guard, not in literal patterns or a repeated variable. This includes a
  literal atom that selects the clause (`:charge_later`), and one variable bound in two arguments,
  bare or inside struct patterns.
- A literal field value inside a struct pattern
  (`%Entity.Booking{status: :held_assignment_initialized}`) goes in a guard too, also with one
  argument.
- A function with one argument keeps a literal as its whole argument
  (`defp maybe_to_master_room_id("")`), and a lookup function with one argument and one clause per
  key keeps all its literal patterns.
- A function whose clauses already match literals in the head keeps that style when a change adds
  an argument to every clause.
- Replace a boolean expression on arguments with a multi-clause private predicate.
- Inside one function, extract values one way, all in the head or all in the body. In a function
  with several clauses, each head keeps only what selects its clause (`anti-patterns.md`, item 6).
- When a sibling function of the module has one head per shape of an argument (bundle and
  non-bundle params), give the new function the same heads, not a `case`.
- Write a guard without `not`. When a clause keeps the general case with a negated guard
  (`when not initialization_params.from_retail_offer`) and a catch-all clause returns a constant
  for the special case, put the special case first with a positive guard, and the general clause
  last.
- A general clause with no guard comes last, also when it is the main case (`review-rules.md` R15
  orders the clauses whose patterns do not overlap).

```elixir
# Not preferred

defp maybe_put_held_booking_assignment(
       return_metadata,
       %Entity.Booking{status: :held_assignment_initialized}
     )

# Preferred

defp maybe_put_held_booking_assignment(return_metadata, %Entity.Booking{} = booking)
     when booking.status == :held_assignment_initialized
```

```elixir
# Not preferred

def check_absolute_margin(
      %Providers.Response.Price{currency_code: currency_code} = retail_price,
      %Providers.Response.Price{currency_code: currency_code} = net_rates_price,
      ...
    ) do

# Preferred

def check_absolute_margin(
      %Providers.Response.Price{} = retail_price,
      %Providers.Response.Price{} = net_rates_price,
      ...
    )
    when retail_price.currency_code == net_rates_price.currency_code do
```

```elixir
# Not preferred

defp authenticate_later_eligible?(%Params.BookingInitialization{} = initialization_params, ...)
     when not initialization_params.from_retail_offer do
  AuthenticateLater.EligibilityChecker.eligible?(...)
end

defp authenticate_later_eligible?(%Params.BookingInitialization{}, _pre_book_expires_at), do: false

# Preferred

defp authenticate_later_eligible?(%Params.BookingInitialization{} = initialization_params, ...)
     when initialization_params.from_retail_offer,
     do: false

defp authenticate_later_eligible?(%Params.BookingInitialization{} = initialization_params, ...) do
  AuthenticateLater.EligibilityChecker.eligible?(...)
end
```

### Receiving Structs as Function Parameters

Prefer to use pattern matching when receiving structs as function parameters (R13). Besides
enhancing readability, it can catch potential type errors at compile time.

```elixir
# Not preferred

defmodule MyModule do
  ...

  @spec my_function(SomeStruct.t()) :: any()
  def my_function(some) do
    ...
  end

  @spec my_private_function(SomeStruct.t(), AnotherStruct.t()) :: any()
  defp my_private_function(some, another) do
    ...
  end
end

# Preferred

defmodule MyModule do
  ...

  @spec my_function(SomeStruct.t()) :: any()
  def my_function(%SomeStruct{} = some) do
    ...
  end

  @spec my_private_function(SomeStruct.t(), AnotherStruct.t()) :: any()
  defp my_private_function(%SomeStruct{} = some, %AnotherStruct{} = another) do
    ...
  end
end
```

Match the struct type with `%Struct{} = var` wherever a struct is bound (R13):

- On the struct arguments in function heads, also `%DateTime{}`, `%Decimal{}`, `%Regex{}`,
  `%Conn{}`, and nested fields like `%Params.OfferCheck{token: token}`. In a head, match the
  struct instead of an `is_struct/2` guard.
- In the `{:ok, %Struct{} = value}` and `{:error, %Entity.Error{} = error}` clauses of `with` and
  `case`.
- In a body that binds a struct to a variable: `%Struct{} = var = fun(...)`, also for a struct
  read from a field: `%Struct{} = var = other.field`.
- In fallback clauses: `%Struct{}` instead of `_var`. The fallback clause is the last clause,
  which takes the struct that the earlier clauses matched with fields or guards.

A body binding matters most in two cases:

- The `@spec` of the call says `| nil`: the match makes a `nil` fail at the binding and not later.
  This holds only when the code then reads a field of the variable. When the code checks the
  variable for `nil` or passes it on, it expects the `nil`, and a match would break it.
- The code updates the variable with `%{var | key: value}`: the match checks the struct type
  where the variable comes from.

A variable that was already matched and only takes a new value under the same name
(`pipeline = put_x(pipeline)`) needs no new match. In test files, apply this rule to `defp`
helpers, not to bindings inside test bodies.

```elixir
# Not preferred

net_price = build_net_price(provider_booking)

# Preferred

%Response.OfferMetadata.Price{} = net_price = build_net_price(provider_booking)
```

In functions with several clauses, match only the fields that select the clause in the head and
extract the other fields in the body. See `anti-patterns.md`, item 6.

## Type Specs

Every `def` and `defp` in lib code has a `@spec`, and so does every public helper in test support.
A callback after `@impl` uses the spec of its `@callback`, and private helpers in `_test.exs`
files do not need one.

Types should be declared using parentheses.

```elixir
# Not preferred

defmodule MyModule do
  ...

  @type age :: pos_integer

  @spec fetch_age(map) :: age
  ...
end

# Preferred

defmodule MyModule do
  ...

  @type age :: pos_integer()

  @spec fetch_age(map()) :: age()
  ...
end
```

When using default parameters, define a spec for each possible usage.

```elixir
# Not preferred

defmodule MyModule do

  @spec log_event(atom(), module(), String.t()) :: :ok
  def log_event(level \\ :debug, module \\ __MODULE__, message \\ "event triggered") do
    ...
  end
end

# Preferred

defmodule MyModule do

  @spec log_event :: :ok
  @spec log_event(atom()) :: :ok
  @spec log_event(atom(), module()) :: :ok
  @spec log_event(atom(), module(), String.t()) :: :ok
  def log_event(level \\ :debug, module \\ __MODULE__, message \\ "event triggered") do
    ...
  end
end
```

When defining callbacks, give a name for each parameter. Those names will be displayed in the
documentation of the behaviour.

```elixir
# Not preferred

defmodule MyBehaviour do
  ...

  @callback search(Params.t(), config()) :: search_response()
end

# Preferred

defmodule MyBehaviour do
  ...

  @callback search(params :: Params.t(), config :: config()) :: search_response()
end
```

For regular functions it is not necessary to specify parameter names in the spec, since the
parameter names in the function definition are displayed in the documentation.

```elixir
# Not preferred

defmodule MyModule do
  ...

  @spec parse_room(room_id :: String.t(), room_name :: String.t()) :: t()
  def parse_room(room_id, room_name), do: ...
end

# Preferred

defmodule MyModule do
  ...

  @spec parse_room(String.t(), String.t()) :: t()
  def parse_room(room_id, room_name), do: ...
end
```

It is advisable to specify names if the function has multiple clauses with distinct definitions or
pattern matching.

```elixir
# Not preferred

defmodule MyModule do
  ...

  @spec parse_movie_tag(String.t(), String.t()) :: t()
  def parse_movie_tag("action:" <> action_id, movie_name), do: ...
  def parse_movie_tag("drama:" <> drama_id, movie_name), do: ...
  def parse_movie_tag("horror:" <> horror_id, movie_name), do: ...
end

# Preferred

defmodule MyModule do
  ...

  @spec parse_movie_tag(genre_id :: String.t(), String.t()) :: t()
  def parse_movie_tag("action:" <> action_id, movie_name), do: ...
  def parse_movie_tag("drama:" <> drama_id, movie_name), do: ...
  def parse_movie_tag("horror:" <> horror_id, movie_name), do: ...
end
```

## Structs

### Data Validation

[Ecto Changeset][9] is recommended to validate input data using embedded schemas, mainly for
external data coming from the API requests. Define the schema with `typed_embedded_schema` from
`TypedEctoSchema`, so the module gets its `t()` type. A plain `embedded_schema` defines no `t()`.

By convention, a `build/1` function could be defined in those schemas to build a new struct using
the given params. It returns `{:ok, struct}` when the parameters are valid, otherwise
`{:error, %Entity.Error{}}` with the validation errors. Its spec is `Entity.result(t())`.

The required and optional fields are assigned to the `@required_fields` and `@optional_fields`
module attributes, and `build/1` uses them to cast and validate. A default value goes on the field
(`default: "json2"`). Do not merge a `@default_params` map into the params, because `Map.merge/2`
overwrites the values the caller sent and mixes string and atom keys.

A full example:

```elixir
defmodule MyNamespace.Params.HotelContract do
  @moduledoc """
  Hotel contract params.
  """

  use TypedEctoSchema

  import Ecto.Changeset

  alias BoFH.Core.Params
  alias BoFH.Entity

  @optional_fields ~w(format output_version sid)a
  @required_fields ~w(ppn_bundle)a

  @primary_key false
  typed_embedded_schema do
    @typedoc "Hotel contract params."

    field :format, :string, default: "json2"
    field :output_version, :integer, default: 3
    field :ppn_bundle, :string
    field :sid, :string
  end

  @doc """
  Builds a new `#{inspect(__MODULE__)}` struct with the given params.

  ## Examples

      iex> #{inspect(__MODULE__)}.build(%{"ppn_bundle" => "bundle"})
      {:ok, %#{inspect(__MODULE__)}{ppn_bundle: "bundle", ...}}

      iex> #{inspect(__MODULE__)}.build(%{})
      {:error, %#{inspect(Entity.Error)}{type: :input_validation, ...}}

  """
  @spec build(map()) :: Entity.result(t())
  def build(params) when is_map(params) do
    %__MODULE__{}
    |> cast(params, @required_fields ++ @optional_fields)
    |> validate_required(@required_fields)
    |> Params.Common.apply_or_error("Invalid hotel contract parameters")
  end
end
```

Outside Core params (for example API processors), the code applies the changeset with
`Ecto.Changeset.apply_action(changeset, :validate)` and builds the error with
`Entity.Error.build_input_validation_error/2`.

### Plain Structs

For structs where validation is not required, [Typed Struct][10] library is recommended to define
fields and type specs with less code.

```elixir
defmodule MyNamespace.Response.Billing do
  @moduledoc """
  Billing response.
  """

  use TypedStruct

  alias MyNamespace.Response.Address

  typedstruct enforce: true do
    @typedoc "Billing response."

    field :address, Address.t(), enforce: false
    field :first_name, String.t()
    field :last_name, String.t()
  end
end
```

## Usage of `with` Statement

A `with` flattens all failure clauses into a single `else` block, so it is hard to know from which
clause the error value came. Avoid [complex else clauses in with][11]: normalize the error of each
step in its own private function, so the `with` needs no complex `else`.

[1]: https://hexdocs.pm/mix/Mix.Tasks.Format.html "Elixir formatter"
[2]: https://hexdocs.pm/credo/basic_usage.html "Credo"
[3]: https://github.com/christopheradams/elixir_style_guide#module-attribute-ordering "Elixir Style Guide"
[4]: https://hexdocs.pm/elixir/sigils.html "Elixir Sigils"
[5]: https://hexdocs.pm/elixir/patterns-and-guards.html#guards "Elixir Guards"
[6]: https://hexdocs.pm/elixir/naming-conventions.html "Elixir naming conventions"
[7]: https://hexdocs.pm/mox "Mox"
[8]: https://hexdocs.pm/elixir/Map.html "Elixir Map"
[9]: https://hexdocs.pm/ecto/Ecto.Changeset.html "Ecto Changeset"
[10]: https://hexdocs.pm/typed_struct "Typed Struct"
[11]: https://hexdocs.pm/elixir/code-anti-patterns.html#complex-else-clauses-in-with "Complex else clauses in with"
[12]: https://hexdocs.pm/credo/Credo.Check.Readability.MultiAlias.html "Credo.Check.Readability.MultiAlias"
