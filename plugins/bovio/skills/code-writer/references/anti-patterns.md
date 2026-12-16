# Anti-Patterns

This is a mandatory checklist of code patterns that must be avoided in all produced code.
After writing any code, verify the output against each anti-pattern listed below. If a violation
is found, refactor the code to use the preferred alternative before finalizing.

## 1. Avoid the Pin Operator for Equality Checks

Do not use the pin operator (`^`) inside `case` to compare a computed value against an existing
variable. This pattern obscures the intent: the reader must understand that `^var` means "match
only if equal to `var`", and the fallback clause silently binds a new variable with a different
value.

Instead, pass the computed value to a `maybe_*` function whose `when` guard compares it
(`coding-guidelines.md`, "Conditional Logic", R14). This makes the equality check visible and
each clause self-explanatory.

```elixir
# Not preferred

case find_net_rates_source_currency(prices) do
  ^target_currency ->
    {:ok, pipeline}

  source_currency ->
    convert_pre_book_net_rates(
      pipeline,
      pre_book_response,
      source_currency,
      target_currency,
      offer_metadata.provider_code
    )
end
```

```elixir
# Preferred

maybe_convert_pre_book_net_rates(
  pipeline,
  pre_book_response,
  find_net_rates_source_currency(prices),
  target_currency,
  offer_metadata.provider_code
)

defp maybe_convert_pre_book_net_rates(
       pipeline,
       _pre_book_response,
       source_currency,
       target_currency,
       _provider_code
     )
     when source_currency == target_currency, do: {:ok, pipeline}

defp maybe_convert_pre_book_net_rates(
       pipeline,
       pre_book_response,
       source_currency,
       target_currency,
       provider_code
     ) do
  convert_pre_book_net_rates(
    pipeline,
    pre_book_response,
    source_currency,
    target_currency,
    provider_code
  )
end
```

The same holds for **same-variable binding**: one variable in two parameters hides the equality
check, so write a `when` guard (R14).

```elixir
# Not preferred — same-variable binding hides the equality check

defp convert_prices(_pipeline, same_currency, same_currency), do: :noop
defp convert_prices(pipeline, source, target), do: ...
```

```elixir
# Preferred: a `when` guard makes the comparison visible

defp maybe_convert_prices(pipeline, source_currency, target_currency)
     when source_currency == target_currency, do: {:ok, pipeline}

defp maybe_convert_prices(pipeline, source_currency, target_currency),
  do: convert_prices(pipeline, source_currency, target_currency)
```

## 2. Avoid Absorbing Dependency Resolution into Transformation Functions

Do not let a function that performs a data transformation also fetch or resolve the
dependencies it needs for that transformation. When a function both retrieves a
resource (I/O) and applies it to transform data (pure logic), it conflates two
responsibilities. This makes the function harder to test, less composable, and
implicitly coupled to the dependency source.

Instead, fetch the dependency in the caller, or in its own private function, and pass it in as a
parameter (R27). The transformation function should receive everything it needs as arguments and
remain a pure data transformation.

```elixir
# Not preferred — the transformation function fetches its own dependency

@spec apply_discount(Order.t(), String.t()) :: Entity.result(Order.t())
defp apply_discount(%Order{} = order, discount_code) do
  with {:ok, discount} <- DiscountStore.fetch_discount(discount_code) do
    {:ok, %{order | total: Decimal.mult(order.total, Decimal.sub(1, discount.rate))}}
  end
end
```

```elixir
# Preferred — the caller resolves the dependency, the function only transforms

@spec apply_discount_code(Order.t(), String.t()) :: Entity.result(Order.t())
defp apply_discount_code(%Order{} = order, discount_code) do
  with {:ok, discount} <- DiscountStore.fetch_discount(discount_code),
       do: {:ok, apply_discount(order, discount)}
end

@spec apply_discount(Order.t(), Discount.t()) :: Order.t()
defp apply_discount(%Order{} = order, %Discount{rate: rate}),
  do: %{order | total: Decimal.mult(order.total, Decimal.sub(1, rate))}
```

Each function keeps one responsibility (R27):

- Keep the decision to run an operation in the caller, the `maybe_*` function (item 4), and call
  the fetch helper only when it is needed. A fetch helper does not decide whether to convert.
- Trigger side effects like tracking outside the function that sends or builds something else.
- In a changeset, a parse function only parses. Each rule is a `validate_<what>/2` changeset
  function that adds the error with an Ecto validation, like
  `Params.CommonValidations.validate_email_format/2` does with `validate_format/3`. Do not let the
  parser return an error atom that the caller carries in a tuple to a function that turns it into
  a changeset error.

```elixir
# Not preferred: the fetch helper decides whether to convert

defp fetch_exchange_rate(currency_code, target_currency_code)
     when currency_code == target_currency_code, do: :ok
```

```elixir
# Preferred: the caller decides

defp maybe_convert_net_rates(%Price{currency_code: currency_code} = price, target_currency_code)
     when currency_code == target_currency_code, do: {:ok, price}
```

## 3. Avoid Nested Conditionals

Do not nest conditional control flow (`if/else`, `case`, `cond`, `with`) inside other conditionals
in the same function body. A function should have at most one level of conditional branching. When
you find nested conditionals, extract the inner block into a named private function. When the
inner and the outer are both `with`, merge the inner steps into the outer `with` instead (R33).

```elixir
# Not preferred — nested if + case

@spec maybe_convert_prices(Pipeline.t(), Providers.Response.PreBook.t(), OfferMetadata.t()) ::
        Entity.result(Pipeline.t())
defp maybe_convert_prices(pipeline, pre_book_response, offer_metadata) do
  target_currency = offer_metadata.net_price.currency
  source_currency = find_source_currency(pre_book_response.prices)

  if source_currency == target_currency do
    {:ok, pipeline}
  else
    case CurrencyRates.fetch_exchange_rate(source_currency, target_currency) do
      {:ok, exchange_rate} ->
        {:ok,
         put_response(
           pipeline,
           PriceConverter.convert(pre_book_response, exchange_rate, target_currency)
         )}

      {:error, reason} ->
        {:error, build_error(reason)}
    end
  end
end
```

```elixir
# Preferred: a guard clause skips the conversion, and a named function holds the `case`

maybe_convert_prices(
  pipeline,
  pre_book_response,
  find_source_currency(pre_book_response.prices),
  offer_metadata.net_price.currency
)

@spec maybe_convert_prices(
        Pipeline.t(),
        Providers.Response.PreBook.t(),
        String.t(),
        String.t()
      ) :: Entity.result(Pipeline.t())
defp maybe_convert_prices(pipeline, _pre_book_response, source_currency, target_currency)
     when source_currency == target_currency,
     do: {:ok, pipeline}

defp maybe_convert_prices(pipeline, pre_book_response, source_currency, target_currency),
  do: convert_prices(pipeline, pre_book_response, source_currency, target_currency)

@spec convert_prices(Pipeline.t(), Providers.Response.PreBook.t(), String.t(), String.t()) ::
        Entity.result(Pipeline.t())
defp convert_prices(pipeline, pre_book_response, source_currency, target_currency) do
  case CurrencyRates.fetch_exchange_rate(source_currency, target_currency) do
    {:ok, exchange_rate} ->
      {:ok,
       put_response(
         pipeline,
         PriceConverter.convert(pre_book_response, exchange_rate, target_currency)
       )}

    {:error, reason} ->
      {:error, build_error(reason)}
  end
end
```

Keep the control flow flat (R33):

- Do not put a `with` inside an anonymous function either. Inline a single-use helper whose body
  is a `with` into the `with` of the caller.
- Move values that only exist to build another value into a private builder, called as one `with`
  step. Build one value (the data of one event) in one function, not across chained private
  functions that each build a part of it.
- Split a long pipeline by extracting a private builder, and keep the `case` or `with` in the
  public function.
- Let the happy path read first, and keep the error path short.

```elixir
# Not preferred: a `with` inside a `with`, and values that only build the bundle params

with {:ok, params1} <- build(booking_params1), {:ok, params2} <- build(booking_params2) do
  bundle_params = %{booking_creation_params1: params1, booking_creation_params2: params2}
  with {:ok, booking_id} <- create(bundle_params), do: {:ok, booking_id}
end
```

```elixir
# Preferred: a private builder is one `with` step

with {:ok, bundle_params} <- build_bundle_creation_params(booking_params1, booking_params2),
     {:ok, booking_id} <- create(bundle_params),
     do: {:ok, booking_id}
```

## 4. Avoid No-Op Clauses in Action-Named Functions

Do not add a clause that does nothing to a function whose name implies it always performs an
action. Functions named with action verbs (`convert_*`, `apply_*`, `build_*`, `execute_*`)
must always perform that action. The decision of whether to skip the action belongs in the
caller, typically a `maybe_*` function (R27, item 2).

```elixir
# Not preferred — convert_prices has a clause that does not convert

defp convert_prices(pipeline, same_currency, same_currency, _code) do
  {:ok, pipeline}
end

defp convert_prices(pipeline, source, target, provider_code) do
  # actual conversion
end
```

```elixir
# Preferred — the caller decides, the action function always acts

defp maybe_convert_prices(pipeline, source_currency, target_currency, _provider_code)
     when source_currency == target_currency, do: {:ok, pipeline}

defp maybe_convert_prices(pipeline, source_currency, target_currency, provider_code),
  do: convert_prices(pipeline, source_currency, target_currency, provider_code)

defp convert_prices(pipeline, source_currency, target_currency, provider_code) do
  # actual conversion — always converts
end
```

## 5. Prefer Named Helpers Over Inline Lookups

Do not write inline `Enum.find`, `Enum.filter`, or `Map.get` operations when the lookup
represents a domain concept. Before writing an inline lookup, search the codebase for an existing
named helper that does the same lookup, and call it. Never copy a helper into your module: when it
is private in another module, move it to a shared module and call it from both (R51). When no
helper exists, extract the lookup into a named private function.

```elixir
# Not preferred — inline lookup with implicit failure (MatchError)

%Providers.Response.Price{currency_code: source_currency} =
  Enum.find(prices, &(&1.type == :net_rates))
```

```elixir
# Preferred — the existing named helper, with an explicit error on failure

%Providers.Response.Price{currency_code: source_currency} =
  SimilarOffers.PriceConverter.find_net_rates_price!(prices)
```

Reuse before you add, for every helper, builder or guard, not only for lookups (R51):

- Before you write a helper, builder or guard, search for an existing one and use or extend it
  (for example `Entity.Price` getters like `get_chargeable_currency/1`,
  `BoVio.Common.Money.to_zero/1`, existing guards).
- When the same logic lives in another module or layer (phone number parsing), extract it to a
  shared module and keep only the caller-specific part in each caller.
- When two modules build the same `Entity.Error` (same type, message and category), add one typed
  builder in `Entity.Error` (`build_caller_token_invalid/1`, like `build_booking_not_found/1`) and
  call it from both.
- Replace near-identical functions with one function driven by data, also helpers in tests: two
  `expect` helpers with the same body for two functions of one mock become one helper that takes
  the function name as an argument.
- Choose the simplest solution: no new dependency or new pattern for what a few lines cover, and
  align with the team before you introduce one. Before you add a library to parse a format, check
  if the service can answer in a format the app already reads (AWS STS answers JSON when the
  request sends `Accept: application/json`, so `Jason` reads it and `saxy` is not needed).

```elixir
# Not preferred: two modules with near-identical converters

defp maybe_convert_pre_book_net_rates_and_cancellation_penalties(%Check.Pipeline{} = pipeline)
defp maybe_convert_pre_book_net_rates_and_cancellation_penalties(%Offer.Pipeline{} = pipeline)

# Not preferred: `Token` and `STSClient` each build the :caller_token_invalid error

defp build_error(reason), do: Entity.Error.build(:caller_token_invalid, ...)
```

```elixir
# Preferred: one shared converter, and each caller only updates its own pipeline

{:ok, pre_book} <- PreBookConverter.convert(pre_book, currency_info)

# Preferred: both modules call one typed builder

Entity.Error.build_caller_token_invalid(reason)
```

## 6. Avoid Complex Extractions in Multi-Clause Heads

In a function with more than one clause, the head holds only what selects the clause: the
patterns that decide which clause runs, and the variables its guard reads. Every other value is
extracted in the body. Bind the whole argument (`%Struct{} = name`) to reach it.

```elixir
# Not preferred: the only decision is :ok vs :error, but the head extracts five values

def maybe_log_booking_substitution(
      {:ok,
       %Booking.Check.Pipeline{
         booking_creation_params: %Params.BookingCreation{
           currency_info: currency_info,
           net_price_params: %Params.NetPrice{} = net_price_params,
           offer_metadata: %OfferMetadata{id: similar_offer_token},
           original_offer_metadata_token: original_offer_metadata_token
         }
       }},
      %OfferMetadata{} = refetched_offer_metadata
    ) do
  ...
end

def maybe_log_booking_substitution({:error, %Booking.Check.Pipeline{}}, _offer_metadata),
  do: :ok
```

```elixir
# Preferred: the head shows the decision, the body extracts what it uses

def maybe_log_booking_substitution(
      {:ok, %Booking.Check.Pipeline{} = pipeline},
      %OfferMetadata{} = refetched_offer_metadata
    ) do
  %Booking.Check.Pipeline{
    booking_creation_params: %Params.BookingCreation{
      currency_info: currency_info,
      net_price_params: %Params.NetPrice{} = net_price_params,
      offer_metadata: %OfferMetadata{id: similar_offer_token},
      original_offer_metadata_token: original_offer_metadata_token
    }
  } = pipeline

  ...
end

def maybe_log_booking_substitution({:error, %Booking.Check.Pipeline{}}, _offer_metadata),
  do: :ok
```

Watch the catch-all clause too: a variable that one clause reads in its guard must not be
extracted in the head of another clause only for the body.

```elixir
# Not preferred: `anchor_currency` is the guard of the first clause, body-only in the second

defp maybe_convert(
       %Pipeline{offer_metadata: %OfferMetadata{currency: anchor_currency}} = pipeline,
       pre_book_currency
     )
     when pre_book_currency == anchor_currency,
     do: pipeline

defp maybe_convert(
       %Pipeline{offer_metadata: %OfferMetadata{currency: anchor_currency}} = pipeline,
       pre_book_currency
     ) do
  convert(pipeline, pre_book_currency, anchor_currency)
end
```

```elixir
# Preferred: the catch-all clause binds the pipeline and extracts in the body

defp maybe_convert(
       %Pipeline{offer_metadata: %OfferMetadata{currency: anchor_currency}} = pipeline,
       pre_book_currency
     )
     when pre_book_currency == anchor_currency,
     do: pipeline

defp maybe_convert(%Pipeline{} = pipeline, pre_book_currency) do
  %Pipeline{offer_metadata: %OfferMetadata{currency: anchor_currency}} = pipeline

  convert(pipeline, pre_book_currency, anchor_currency)
end
```

R14 (`coding-guidelines.md`, "Conditional Logic") extracts values one way in a single-clause
function; in a multi-clause function, one clause can extract a value in its head and another
clause in its body, as above.

**Self-check**: for each variable bound in the head of a multi-clause function, ask "does a
pattern or guard of this clause need it to decide?". If not, move it to the body.

**Does not apply to**:

- Single-clause functions: there is no decision to hide, so extracting in the head is the
  project style (see "Receiving Structs as Function Parameters" in `coding-guidelines.md`).
- Selector clauses, where the clause decides where a value lives and the extracted value is the
  return value:

  ```elixir
  defp original_retail_price(%Pipeline{
         offer_metadata: %OfferMetadata{retail_price: retail_price} = offer_metadata
       })
       when offer_metadata.booking_type == :assisted,
       do: retail_price
  ```

- Very small functions (two short clauses, one extraction), like the example of the Elixir docs.

When moving or splitting code, keep the head shape of the original: moving is a common moment
to introduce this anti-pattern.

**Why this matters**: with several clauses, the reader first needs to know which clause runs.
Every body-only extraction in a head is noise in that reading, and the same variable name can
mean "decides the clause" in one clause and "used in the body" in another. See
[Complex extractions in clauses](https://elixir.hexdocs.pm/code-anti-patterns.html#complex-extractions-in-clauses).
