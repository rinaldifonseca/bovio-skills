# BoVio API

Facts of the BoVio API (`bofh-api`) that the other references build on. Read this file only in a
BoVio API checkout, which has the `apps/core/` folder.

## Umbrella Apps

- `api`: Phoenix web layer (`api_web`: controllers, plugs, router, OpenAPI) and processors
  (`api/processors`: request params parsing and response building per consumer)
- `core`: Business logic orchestration
- `data`: DynamoDB repositories and persistence
- `entity`: Shared schemas and data structures
- `hotel_content`: Hotel information management
- `notifier`: Communication services
- `tracking`: Analytics events (Segment)
- `common`: Shared utilities

**Data flow**: API → Core → Provider/Payment → Data → Events → Response

**Provider integrations**: the adapters live in the `bofh_providers` package, not in this
repository. Core calls them through `BoFH.Core.ProvidersInterface`. A change to an adapter goes
to the `bofh_providers` repository.

**Database**: when a Core module reads or writes the database, follow `core-data-guidelines.md`.

## Project Modules

The rules of the other references name these modules:

- Logger: `BoFH.Common.Logger` (R57).
- Errors: `Entity.Error`, and `Entity.result(t)` in specs (R53).
- Test asserts: the app's `Test.Assert` module, `Assert.json_log` (R30) and
  `Test.Assert.flexible/3` (R28).
- Test values: the `Factory` helpers (R05), `Factory.booking_id/0`, `Factory.uuid/0`,
  `Factory.utc_now/0` and the others that R05 lists.

## Mocks

Tests mock through `BoFH.Mock`: they `import BoFH.Mock` and `setup :verify_on_exit!`, never Mox
or Mimic directly.

- A plain module is mocked with Mimic: add it to `modules_to_mock` in the app's
  `test/test_helper.exs`.
- A behaviour is mocked with Mox in the app's `test/support/mocks.ex`:
  `BoFH.Mock.Mocker.setup(:mox, modules_to_mock: [MyNamespace.CurrencyRates])`. That file only
  sets up the Mox mocks.
- The shared `assert_*` and `expect_*` helpers live in the modules of
  `apps/*/test/support/mocks/` (`Mocks.External.Data`, `Mocks.External.Tracking`,
  `Mocks.CurrencyRates`).

## Factories

Factories are in `apps/{app_name}/test/support/factory/`, one folder per domain:

```text
apps/core/test/support/factory/
├── entity/           # Entity struct factories (Booking, Invoice, etc.)
├── params/           # Params struct factories (Booking, Payment, etc.)
├── events/           # Event factories
├── data/             # Data schema factories
└── ...
```

| Factory Module         | Usage                                  | Builds                   |
|------------------------|----------------------------------------|--------------------------|
| Factory.Params.Booking | Factory.Params.Booking.build(:booking) | BoFH.Core.Params.Booking |
| Factory.Entity.Booking | Factory.Entity.Booking.build(:booking) | BoFH.Entity.Booking      |
| Factory.Entity.Invoice | Factory.Entity.Invoice.build(:invoice) | BoFH.Entity.Invoice      |

```elixir
alias BoFH.Core.Test.Factory

# Params.Booking
booking_params = Factory.Params.Booking.build(:booking, fulfillment_date: nil, refundable: true)

# Entity.Booking
booking = Factory.Entity.Booking.build(:booking, refundable: false)
```

## Commands

- `make credo`: the Credo run of CI
- `make dialyzer`: type checking
