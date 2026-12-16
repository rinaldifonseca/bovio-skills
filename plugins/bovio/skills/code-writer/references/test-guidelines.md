# Test Guidelines

[ExUnit][1] is the recommended unit testing framework to be used. Tests mock through `BoFH.Mock`:
they `import BoFH.Mock` and `setup :verify_on_exit!`, never Mox or Mimic directly. A plain module
is mocked with [Mimic][5]: add it to `modules_to_mock` in the app's `test/test_helper.exs`. A
behaviour (a module that talks to an external system or must change per environment) is mocked
with [Mox][2] in the app's `test/support/mocks.ex`. That file only sets up the Mox mocks; the
shared `assert_*` and `expect_*` helpers that tests call live in the modules of
`test/support/mocks/` (`Mocks.External.Data`).

## Unit Tests

Unit tests are mandatory. If unit tests are not written for a specific feature or implementation,
a reason should be given and clearly stated in code comments or another type of documentation.

The unit tests should cover all the possible scenarios and conditions for a given function.

If there are too many test scenarios for a function or module, it could be a signal that the
function or module is doing more than it should do (e.g. having more than one responsibility). In
that case, it is recommended to review the design of the implementation.

Unit tests should be asynchronous by default. If for some reason the test cannot be asynchronous,
write a comment right above `use ...` explaining why.

Group unit tests by module: each module has its own test file.

### Conventions

- Create an alias named `Subject` for the module being tested, and always call functions using the
  `Subject` alias, never directly to the module being tested. Put the `Subject` alias alone, with
  a blank line before and after it.
- Avoid more than one assertion inside a `test` block. The exceptions are the log and the
  persisted data of the scenario the test already runs (`review-rules.md` R28 and R30).
- Create a `describe` block with the function name and arity for each function being tested.
  Use one `describe` block per function.
- For each test scenario/condition use the `test` block, describing what the function does using
  English in the third person of the present tense. For example, a function that returns a
  currency rate: `test "returns the currency rate" do`. When the scenarios differ only by the
  input value, do not write one test by hand for each value. Follow `review-rules.md` R02 and
  generate them with `for`.
- A condition starts with "when" and comes before the result: `when <condition>, <result>` (R01,
  see [Test Descriptions](#test-descriptions)).
- Avoid using module attributes as variables to background scenarios, prefer assign variables in
  `setup` blocks.
- [Avoid using tags to define the context](#usage-of-exunit-tags). Prefer callbacks instead and
  only use tags to modify the context if required. R02 is the exception. A `for` that generates
  tests passes its values through tags.
- The [coding guidelines](coding-guidelines.md) are also applied when writing tests.

A full example:

```elixir
defmodule MyNamespace.Response.ErrorTest do
  use ExUnit.Case, async: true

  alias MyNamespace.Response.Error, as: Subject

  alias MyNamespace.Test.Factory

  doctest Subject

  setup :provider_code

  describe "build/4" do
    test "returns the error", %{provider_code: provider_code} do
      type = :error_type
      message = "Error message"
      details = %{one: 1, two: 22}

      expected_error =
        Factory.Error.build(:error,
          details: details,
          message: message,
          provider_code: provider_code,
          type: type
        )

      assert Subject.build(provider_code, type, message, details) == expected_error
    end

    test "when details are not given, returns the error with empty details", %{
      provider_code: provider_code
    } do
      type = :catastrophe
      message = "Castrophic error!"

      expected_error =
        Factory.Error.build(:error, message: message, provider_code: provider_code, type: type)

      assert Subject.build(provider_code, type, message) == expected_error
    end
  end

  defp provider_code(_context), do: {:ok, provider_code: Factory.provider_code()}
end
```

### What to Test

- Every changed public function: the main success case, each error it returns, and each edge
  case the change handles (`nil`, empty, boundary values).
- Each new clause or guard gets a test that reaches that clause, and fails when the clause is
  removed.
- The cases the story says to keep unchanged.
- The return value, not only the side effects.
- A new `.ex` file gets its `_test.exs`. When you rename or remove a public function, update or
  remove its tests.
- For mocks (R29):
  - Use or add the shared `assert_*` and `expect_*` helpers in `test/support/mocks/`
    (`Mocks.External.Data`, `Mocks.External.Tracking`, `Mocks.CurrencyRates`). Search
    `apps/*/test/support/mocks/` before you write a raw `expect` or a local `expect_*` helper.
    Pick the highest-level helper that still runs the code under test, and give it the value that
    function returns (the converted `{:error, expected_error}`, not the raw client error). A
    partial check inside a raw `expect`, such as `refute Map.has_key?(params, :currency_info)`, is
    weaker than the full match of the helper.
  - Use `expect` when the call must happen, and assert the received arguments in its body, not
    pinned in the fn head. Use `stub` when the call or its arguments do not matter.
  - Move expectations repeated across tests to a helper or to `setup`: stub the ID and time
    generators once. Pipe several `stub` and `expect` calls on the same mock.

### Test Descriptions

Write a description with a condition as `when <condition>, <result>` (R01), for example
`test "when tax rules are applied, returns prices with taxes" do`. Integration tests
(`apps/api/integration/`) follow the same format.

- A condition written as `with ...` or `without ...` takes the `when` form too, and so does a
  condition hidden after the result (see the example below).
- The main scenario of a function has no condition and reads best as the result alone:
  `sends the cancellation penalties in the chargeable currency`, not
  `with cancellation penalties, sends them ...`.
- No `when` in `describe` names or in tests without a condition.
- A test that sets up or asserts a case its siblings do not (the token does not sign a header) has
  a condition: write it, like the other tests of the file.

```elixir
# Not preferred

test "with the X-Affiliate-Id header, returns the conn with the affiliate_id param" do
test "rejects guests #{inspect(guests)} with a #{validation} validation error" do

# Preferred

test "when the X-Affiliate-Id header is present, returns the conn with the affiliate_id param" do
test "when the guests value is #{inspect(guests)}, returns an invalid changeset" do
```

Prefer one line: tighten the wording until `test "..." do` fits in 98 columns. Never join the
parts of a description with `<>`. When you touch an old test with a `<>` description, fix it.

When the test description does not fit in a single line, use a heredoc with `\` at the end of
every line. Put the conditions on the first line while they fit in 98 columns, and break only
before the result: the result starts a new line and stays on one line when it fits. Conditions
that do not fit on one line continue on the next line. Never break inside a condition or a
phrase.

```elixir
test """
     when the details are not given and the provider code is invalid, \
     returns the error with invalid provider details\
     """,
     %{provider_code: provider_code} do
  # ...
end
```

```elixir
# Not preferred: the break is inside the result

test """
     when the provider update params are invalid, converts the provider error and does not \
     update the provider\
     """,

# Preferred

test """
     when the provider update params are invalid, \
     converts the provider error and does not update the provider\
     """,
```

```elixir
# Not preferred: the conditions fit on the first line, but they are broken

test """
     when the provider offer is assisted \
     and the pre-book has no chargeable price, \
     raises an ArgumentError\
     """,

# Preferred

test """
     when the provider offer is assisted and the pre-book has no chargeable price, \
     raises an ArgumentError\
     """,
```

Note that the last line should not have a space between the last word and `\` in order to avoid
an extra space as the last character of the resulting string.

Also note that the maximum length of the full test description (which is concatenation of the
`prefix "test "`, the describe description, and the test description) is `255` characters, since
the full test description is generated as an atom (see [4]). To adjust your test, move the
existing description to a comment and reword your description to fit the boundary:

```elixir
# when the pre-book fails
#   tracks the offer error
#   tracks the payment error
#   updates bookings status to :error
#   inserts bookings status metadata with decorated error details
#   inserts bookings errors
#   returns a decorated error
test "when the pre-book fails, tracks events, syncs records, and returns error", %{
  provider_code: provider_code
} do
  # ...
end
```

### Usage of ExUnit Tags

In ExUnit, the context is used to pass information from the callbacks to the test. In order to
pass information from the test to the callback, ExUnit provides [tags][3].

Callbacks should be used to defined the context of the tests. ExUnit tags are recommended to be
used only when there is the need to change the context defined in a callback for specific tests.
A `for` that generates tests which differ only by input is the other case. It passes the loop
values through tags, as `review-rules.md` R02 requires.

The following example defines a context and changes its content for a specific test:

```elixir
# Not preferred: the tags are the context, and each test builds its data from them

describe "cancel/1" do
  @describetag booking_status: :confirmed

  test "cancels the booking", %{booking_status: booking_status} do
    booking = Factory.Entity.Booking.build(:booking, status: booking_status)

    assert Subject.cancel(booking) == :ok
  end

  @tag booking_status: :cancelled
  test "when the booking is cancelled, returns the error", %{booking_status: booking_status} do
    booking = Factory.Entity.Booking.build(:booking, status: booking_status)
    expected_error = Factory.Entity.Error.build(:error_booking_already_cancelled)

    assert Subject.cancel(booking) == {:error, expected_error}
  end
end

# Preferred: a setup function builds the context, and a tag changes it for one test

describe "cancel/1" do
  @describetag booking_status: :confirmed

  setup :booking

  test "cancels the booking", %{booking: booking} do
    assert Subject.cancel(booking) == :ok
  end

  @tag booking_status: :cancelled
  test "when the booking is cancelled, returns the error", %{booking: booking} do
    expected_error = Factory.Entity.Error.build(:error_booking_already_cancelled)

    assert Subject.cancel(booking) == {:error, expected_error}
  end
end

defp booking(context),
  do: {:ok, booking: Factory.Entity.Booking.build(:booking, status: context.booking_status)}
```

### Assert the Function Being Tested, Not the Expected Value

The assertion should be made in the result of the function being tested, not in the expected
value. In other words, set the expected value on right side of the assertion operator.

```elixir
# Not preferred

assert expected_value == Subject.my_function(param1)

# Preferred

assert Subject.my_function(param1) == expected_value
```

Of course, inverting the position will produce the same results, but a more natural way to read an
assertion statement is:

> assert that the result of the given function call satisfies an expected value

## Doctests

The purpose of doctests is to make sure the code documentation is up to date, providing accurate
code examples. When some implementation changes, the documentation should reflect those changes,
and the doctests can guarantee the code examples are still up to date and runnable.

Add doctests scenarios that could be relevant to the readers of the documention. It is recommended
to add at least one "happy path" scenario. On the other hand, pay attention to avoid overlaps with
unit tests, not all the test conditions need to be present in the doctests.

Doctests and unit tests run together, but they have distinct purposes. Doctests are not unit
tests, DO NOT use doctests as unit tests. Even if a test scenario is covered by a doctest, the
same scenario must exist in the unit test suite.

Write doc examples for all the public functions. Run them as doctests only when they are runnable
and need no mocks. These are the exceptions:

- The function depends on another modules that are injected and requires a mock implementation.
- The input and/or the output are big and not easy to maintain. Use common sense to identify those
  cases and decide if it is worth adding the doctest.

In the cases mentioned above, keep the examples in the documentation with fake values. When some
examples of the module run, run only those with `doctest Subject, only: [name: arity]`, or skip
the others with `doctest Subject, except: [name: arity]`. When no example runs, leave the
`doctest` call out of the unit test.

[1]: https://hexdocs.pm/ex_unit "ExUnit testing framework"
[2]: https://hexdocs.pm/mox "Mox library"
[3]: https://hexdocs.pm/ex_unit/ExUnit.Case.html#module-tags "ExUnit tags"
[4]: https://www.erlang.org/doc/system/system_limits "Erlang System Limits"
[5]: https://hexdocs.pm/mimic "Mimic library"

## Factories

Factories are located in `apps/{app_name}/test/support/factory/` directories, organized by
domain:

```text
apps/core/test/support/factory/
├── entity/           # Entity struct factories (Booking, Invoice, etc.)
├── params/           # Params struct factories (Booking, Payment, etc.)
├── events/           # Event factories
├── data/             # Data schema factories
└── ...
```

### Key Factories

| Factory Module         | Usage                                  | Builds                   |
|------------------------|----------------------------------------|--------------------------|
| Factory.Params.Booking | Factory.Params.Booking.build(:booking) | BoFH.Core.Params.Booking |
| Factory.Entity.Booking | Factory.Entity.Booking.build(:booking) | BoFH.Entity.Booking      |
| Factory.Entity.Invoice | Factory.Entity.Invoice.build(:invoice) | BoFH.Entity.Invoice      |

### Factory Library

Uses ExMachina (`use ExMachina` or `use ExMachina.Ecto`, like the sibling factory files) with
standard functions:

- `build(:factory_name)` - builds struct without persistence
- `build(:factory_name, attrs)` - builds with overrides
- `build_list(n, :factory_name)` - builds list of n structs

### Example Usage in Tests

```elixir
alias BoFH.Core.Test.Factory

# Params.Booking
booking_params = Factory.Params.Booking.build(:booking, fulfillment_date: nil, refundable: true)

# Entity.Booking
booking = Factory.Entity.Booking.build(:booking, refundable: false)
```

When writing tests in this codebase:

- Use `Factory.Params.Booking.build(:booking)` for Params.Booking structs
- Use `Factory.Entity.Booking.build(:booking)` for Entity.Booking structs
- Factories are in `apps/{app}/test/support/factory/{domain}/`
- Pass only the fields the test depends on to `build/2`:
  `Factory.Entity.Booking.build(:booking, status: :confirmed)`
