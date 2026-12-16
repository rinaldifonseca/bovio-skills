# Type Specification Guidelines

This document provides guidelines for writing precise Dialyzer type specifications (`@spec` and `@type`)
in Elixir code. The goal is to create type specs that accurately document the actual types a function
can receive and return, rather than overly broad theoretical maximums.

## Core Principle

**Type specs should document actual types, not theoretical maximums.**

A type specification serves as documentation and a contract. It should tell other developers (and
Dialyzer) exactly what types a function actually handles, not what it might theoretically accept.

## Guidelines

### 1. Analyze Actual Input Types from Call Sites

Before writing a type spec, examine what the function clauses and guards accept. A public
function is a contract: spec what its clauses accept, with the existing domain type, even when
the current callers pass fewer values. For a private function, also examine where it is called,
and narrow the spec to the values the callers pass:

```elixir
# In the codebase, this private function is only ever called with:
# - update_status(booking, :pending)
# - update_status(booking, :confirmed)

# ❌ WRONG - Uses full type when only specific values are used
@type booking_status :: :cancelled | :confirmed | :failed | :pending | :refunded

@spec update_status(Booking.t(), booking_status()) :: {:ok, Booking.t()}
defp update_status(%Booking{} = booking, status), do: ...

# ✅ CORRECT - Documents actual usage
@spec update_status(Booking.t(), :confirmed | :pending) :: {:ok, Booking.t()}
defp update_status(%Booking{} = booking, status), do: ...
```

### 2. Analyze Actual Return Types from Execution Paths

Trace through all code paths to identify what the function actually returns:

```elixir
# Function only returns :ok or {:error, :not_found} in practice

# ❌ WRONG - Overly broad return type
@spec find_booking(String.t()) :: {:ok, Booking.t()} | {:error, atom()}
def find_booking(id) do
  case Repo.get(id) do
    nil -> {:error, :not_found}
    booking -> {:ok, booking}
  end
end

# ✅ CORRECT - Specific return type
@spec find_booking(String.t()) :: {:ok, Booking.t()} | {:error, :not_found}
def find_booking(id) do
  case Repo.get(id) do
    nil -> {:error, :not_found}
    booking -> {:ok, booking}
  end
end
```

Make the `@spec` match what the function really returns (R48): every clause, the real error shape,
and `| nil` for a `maybe_` function, unless the `nil` comes from a `nil` input (then write one spec
per input shape, `review-rules.md` R49 and section 5). Use the most specific existing type
(`Entity.Booking.status()`, not `atom()`), the project aliases (`Entity.result(t)`,
`Entity.error()`) and the local type aliases of the module.

```elixir
# ❌ WRONG - Spells out the result type, and atom() hides the existing status type
@spec fetch_status(String.t()) :: {:ok, atom()} | {:error, Entity.Error.t()}

# ✅ CORRECT - The project alias and the most specific existing type
@spec fetch_status(String.t()) :: Entity.result(Entity.Booking.status())
```

### 3. Prefer Specific Types Over Broad Custom Types

When a function only handles a subset of a custom type, use the specific subset:

```elixir
@type payment_status :: :authorized | :captured | :failed | :pending | :refunded

# Function only handles the :authorized and :captured statuses

# ❌ WRONG - Uses full custom type
@spec build_success_message(payment_status()) :: String.t()
def build_success_message(payment_status) when payment_status in ~w(authorized captured)a,
  do: ...

# ✅ CORRECT - Documents actual accepted values
@spec build_success_message(:authorized | :captured) :: String.t()
def build_success_message(payment_status) when payment_status in ~w(authorized captured)a,
  do: ...

# Even better with a dedicated type if used multiple times:
@type successful_payment_status :: :authorized | :captured

@spec build_success_message(successful_payment_status()) :: String.t()
def build_success_message(payment_status) when payment_status in ~w(authorized captured)a,
  do: ...
```

### 4. Use Union Types for Limited Value Sets

When a parameter accepts only specific values, enumerate them:

```elixir
# ❌ WRONG - atom() is too broad
@spec set_log_level(atom()) :: :ok
def set_log_level(level) when level in ~w(debug error info warning)a, do: ...

# ✅ CORRECT - Enumerated values
@spec set_log_level(:debug | :error | :info | :warning) :: :ok
def set_log_level(level) when level in ~w(debug error info warning)a, do: ...
```

### 5. Document Nil Possibilities Explicitly

Be explicit about whether nil is a valid input or output:

```elixir
# ❌ WRONG - The spec hides that nil is a valid input and output
@spec maybe_to_utc_datetime(DateTime.t()) :: DateTime.t()
def maybe_to_utc_datetime(%DateTime{} = datetime), do: DateTime.shift_zone!(datetime, "Etc/UTC")
def maybe_to_utc_datetime(nil), do: nil

# ✅ CORRECT - One spec per input shape, so nil gives nil (review rule R49)
@spec maybe_to_utc_datetime(DateTime.t()) :: DateTime.t()
@spec maybe_to_utc_datetime(nil) :: nil
def maybe_to_utc_datetime(%DateTime{} = datetime), do: DateTime.shift_zone!(datetime, "Etc/UTC")
def maybe_to_utc_datetime(nil), do: nil
```

### 6. Private Functions Also Need Precise Specs

Private functions benefit from precise specs too - they help with internal documentation
and catch bugs during development:

```elixir
# ❌ WRONG - Too generic for internal function
@spec format_value(term()) :: String.t()
defp format_value(value), do: ...

# ✅ CORRECT - Documents what the function actually handles
@spec format_value(integer() | float() | Decimal.t()) :: String.t()
defp format_value(value) when is_integer(value), do: Integer.to_string(value)
defp format_value(value) when is_float(value), do: Float.to_string(value)
defp format_value(%Decimal{} = value), do: Decimal.to_string(value)
```

## Analysis Process

When writing type specs, follow this process:

1. **Identify what the clauses accept** - Read the patterns and guards of every clause
2. **List actual input values** - For a private function, search the codebase for all places it
   is called. What types/values are actually passed?
3. **Trace execution paths** - Follow the code to see all possible return values
4. **Document the intersection** - Your spec should cover actual usage, not theoretical possibilities
5. **Keep public contracts whole** - A public function accepts what its clauses and guards accept.
   Use the existing domain type for it (`Entity.Booking.status()`), not only the values the
   current callers pass

## When to Use Broader Types

Broader types are appropriate when:

1. **Public API contracts** - External callers may pass any valid value
2. **Callback implementations** - Must match the behaviour's callback spec
3. **Generic utilities** - Functions designed to work with any input (e.g., `inspect/1`)
4. **Protocol implementations** - Must handle the protocol's defined types

Even in these cases, prefer the most specific type that accurately represents the function's behavior.
