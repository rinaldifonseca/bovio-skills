# Core Data Architecture Guidelines

This document describes the design decisions and testing guidelines for working with `BoFH.Core.Data`
modules.

## Design Decision

There is an important design decision that should be applied to all changes in Core: **the
consumption of `BoFH.Data` modules within Core must be strictly limited to the `BoFH.Core.Data`
namespace**.

### Key Rules

1. **Do NOT call `BoFH.Data.Entity` functions directly** in Core business modules for fetching,
   inserting, or updating data.

2. **All database communication within Core should go through** the modules inside the
   `BoFH.Core.Data` namespace (e.g., `BoFH.Core.Data.Booking`, `BoFH.Core.Data.ProviderBooking`)
   (R25).

3. **Create new functions** for interacting with the database that do not yet exist within the
   `BoFH.Core.Data` namespace.

4. **Call `BoFH.Tracking` only from the `BoFH.Core.Tracking.*` namespace**, in the same way. Put a
   new parser for `BoFH.Data` or `BoFH.Tracking` in its Core namespace
   (`BoFH.Core.Tracking.Parser.*`), also when only one flow uses it.

5. **Elsewhere in Core, use the existing `Core.Data.*` or `Core.Tracking` module** (for example
   `Core.Data.BrandConfig`).

6. **Build the insert params inside the `Core.Data` insert function**, with a parser when needed.

7. **When you migrate a module to entities**, remove its remaining `BoFH.Data.Entity`,
   `BoFH.Providers` and `Core.result()` references, or track the rest in a story.

```elixir
# Not preferred

# apps/core/lib/core/release.ex
alias BoFH.Data

# apps/core/lib/core/held_booking/assignment/parser/tracking.ex
defmodule BoFH.Core.HeldBooking.Assignment.Parser.Tracking do

# Preferred

alias BoFH.Core.Data
# ...
Data.BrandConfig.insert_brand_config(params)

defmodule BoFH.Core.Tracking.Parser.BookingRequested do
```

### Benefits

Centralising database interactions in an internal Core namespace provides:

- **Better control** over data access
- **Reduced redundancy** (e.g., different functions performing the same or similar database operations)
- **Prevention of unnecessary multiple database calls** within the same booking flow (e.g., fetching
  a booking before an update and then fetching it again inside the update function)

### Trade-offs

Some functions end up being simple delegations to `BoFH.Data.Entity`. Keep them, and write them
with `defdelegate` (`review-rules.md` R31): they are the only way Core reaches the data app.

## Testing Guidelines

Core tests mock at the agreed boundary (R04). Follow the approach of the sibling tests.

### Testing Core Business Modules

Testing guideline for Core business modules that perform data operations (via modules within
`BoFH.Core.Data` namespace):

1. **Mock the `BoFH.Data.Entity` module** - it is the external dependency from Core. Never mock the
   modules inside the `BoFH.Core.Data` namespace.

2. **Always use helper functions** from `BoFH.Core.Test.Mocks.External.Data` module to set mock
   expectations for `BoFH.Data.Entity` functions in unit tests.

3. **Create new helper functions** to set mock expectations for `BoFH.Data.Entity` functions that do
   not yet exist in `BoFH.Core.Test.Mocks.External.Data` module.

#### Example

```elixir
defmodule BoFH.Core.MyModule do
  alias BoFH.Core.Data
  alias BoFH.Entity

  def do_something(booking_id) do
    with {:ok, %Entity.Booking{} = booking} <- Data.Booking.fetch(booking_id) do
      # Some implementation
      {:ok, result}
    end
  end
end

defmodule BoFH.Core.MyModuleTest do
  use ExUnit.Case, async: true

  import BoFH.Mock

  alias BoFH.Core.MyModule, as: Subject

  alias BoFH.Core.Test.Mocks

  setup :verify_on_exit!

  describe "do_something/1" do
    test "does something", %{booking: booking, booking_id: booking_id} do
      Mocks.External.Data.assert_fetch_booking(booking_id, {:ok, booking})

      assert Subject.do_something(booking_id) == {:ok, expected_result}
    end
  end
end
```

### Testing Core Data Modules

Testing guideline for Core data modules (modules within `BoFH.Core.Data` namespace):

1. **Use real database data** in tests. For example, if a test involves fetching records, insert the
   required data into the database during the test setup.

2. **Insert data using appropriate modules** - `BoFH.Data.Entity`, `BoFH.Data`, or `BoFH.Data.Repo`
   may be used in specific cases. Choose the option that best fits your test scenario.

3. **Verify both persisted and returned data** - for tests involving insertions or updates, check
   both the data persisted in the database and the data returned by the function.

4. **Do NOT mock `BoFH.Data.Entity`** - some existing Core data module tests still mock this
   dependency. When updating those functions, refactor the tests to use real database data instead.
   A pure delegation (`defdelegate`) is the exception: test it by mocking its delegate
   (R04, and `review-rules.md` R37).

#### Example

```elixir
defmodule BoFH.Core.Data.Something do
  alias BoFH.Data

  def insert(params) do
    # Some additional implementation.
    Data.Entity.insert_something(params)
  end
end

defmodule BoFH.Core.Data.SomethingTest do
  use ExUnit.Case, async: true

  alias BoFH.Core.Data.Something, as: Subject

  alias BoFH.Core.Test.Factory
  alias BoFH.Data
  alias BoFH.Test

  describe "insert/1" do
    test "inserts something", %{id: id, params: params} do
      {:ok, inserted_something} = Subject.insert(params)
      {:ok, persisted_something} = Data.Entity.fetch_something(id)

      expected_something = Factory.Entity.Something.build(:something, id: id)

      # `flexible/2` validates the volatile fields, like `inserted_at` and `updated_at`.
      Test.Assert.flexible(inserted_something, expected_something)
      Test.Assert.flexible(persisted_something, expected_something)
    end
  end
end
```

## Summary

| Module Type | Database Access | Testing Approach |
|-------------|-----------------|------------------|
| Core business modules | Via `BoFH.Core.Data.*` | Mock `BoFH.Data.Entity` using `Mocks.External.Data` helpers |
| Core data modules | Direct `BoFH.Data.Entity` | Use real database, no mocking (a pure delegation mocks its delegate) |
