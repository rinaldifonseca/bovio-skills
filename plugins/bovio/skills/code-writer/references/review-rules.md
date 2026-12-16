# Review rules

Rules from real review comments on this codebase. Each rule has an ID (`R16`), which the other
references and the messages of the checks use. Keep the ID when you change a rule. A rule you
bring from the design-review catalog keeps the ID it has there, so both name the same rule. A rule
with a `- see:` line lives in the topic reference and section that the line names: read it and
change it there.

## tests-structure

### R01. Test description format: one line, `when <condition>, <result>`
- severity: nit
- see: `test-guidelines.md`, "Test Descriptions"

### R02. Test module structure
- severity: nit
- rule: Put data shared by the tests of a `describe` (IDs, params) in `setup`. Build it with named private setup functions (`setup ~w(booking provider_booking)a`) like the sibling test modules, not with a big inline `setup context do` block. A setup function returns `{:ok, key: value}`, or `:ok` when it adds nothing to the context, never a changed context map. Add a comment that says why when a module runs with `async: false`. Order `describe` blocks like the functions in the module under test. When tests differ only by input, generate them with a top-level `for` and pass the loop values through tags, not `unquote`. Keep new tests above a legacy section marked for removal. When you touch an old test, apply `test-guidelines.md` to it.
- example:
  ```elixir
  # before
  defp booking_id(context), do: Map.put(context, :booking_id, Factory.booking_id())
  defp store_profile_key(_context) do
    Profiles.Current.store_key("profilekey")
    {:ok, []}
  end
  # after
  defp booking_id(_context), do: {:ok, booking_id: Factory.booking_id()}
  defp store_profile_key(_context) do
    Profiles.Current.store_key("profilekey")
    :ok
  end
  ```

### R03. Test descriptions say the behavior in plain domain words
- severity: nit
- rule: Describe the checked behavior in plain domain words, not snake_case identifiers, module names, tuples or raw values like `nil`. Use the verb of what the subject does (a builder builds, it does not commit) and the existing status words of the domain (confirm, not commit). Name the exact field (`the customer booking status is :confirmed`, not `the customer booking is confirmed`), every behavior the test checks, the outcome that makes it different from its siblings, and the exact exception (`raises FunctionClauseError`). No rationale ("so the event routes back to the held consumer") and no unexplained jargon. Start with a lowercase letter. Keep Shortcut story IDs out of the description and put them in a comment.
- example:
  ```elixir
  # before
  test "returns offer expired error (SC-169781: AB now matches MOR behavior)" do
  test "when the metadata carries a struct value, commits it untouched", %{  # a parser
  # after
  # SC-169781: assisted bookings now behave like merchant of record bookings.
  test "when the price changed, returns an offer expired error" do
  test "when the metadata carries a struct value, builds it untouched", %{
  ```

### R04. Core tests mock at the agreed boundary
- severity: must
- see: `core-data-guidelines.md`, "Testing Guidelines"

## docs

### R08. Write the why where the code is, and keep it true
- severity: should
- rule: When code is not obvious, explain it in a comment or `@doc`: a deliberate order (a middleware list where one middleware must wrap another), a hard match that crashes on purpose, a cryptic constant, a choice like "only the first room", a deliberate omission (a type that covers only some of the values the guidelines list, a schema field left out of the cast lists on purpose), a usage constraint (a function that must run in the process that holds the Logger metadata). When a doc states a behavior that is not obvious (`A 401 reply also has the WWW-Authenticate header`), say why. Document the business rules, validations and defaults in the `@doc` of the public function that applies them. When you had to explain something in a review reply or the PR description, put it in the code. When a test is the first to use a mechanism (Dynamo transactions), explain in the test how to test it. Add `@doc` and `@spec` to public helpers in test support. In a `@doc`, keep only the rules a reader cannot see in the code: do not repeat the struct literal or the field mapping below it, and put what describes the whole module's output in the `@moduledoc`. Keep docs and comments true: every promise ("always", "every", a list of handled types) holds for every clause, what `nil` or a missing value means is what the code does with it in every case, no stale lists of callers or modules, the exact exception a function raises (also when it raises only on some input, like an empty ID), the specific module instead of "the adapter", and comments next to changed code updated in the same change. In a stacked PR, rebase on the base branch and update the comments, test comments too, that describe a state the base changed. In docs pages (`docs/*.md`), describe the behavior and the algorithm (the what), not the functions and modules that implement it (the how). Do not leave an open question for the clients in a consumer docs page ("it is not confirmed yet that CloudFront adds them"): check the behavior and state what the endpoint does, like the page of the sibling or previous version of the endpoint.
- example:
  ```elixir
  # before
  {:ok, %Entity.Booking{} = booking} = Data.Booking.fetch(booking_id)
  # after
  # The booking was inserted in the previous step, so a missing booking is a bug: let it crash.
  {:ok, %Entity.Booking{} = booking} = Data.Booking.fetch(booking_id)
  ```

### R09. Update the companion files of what you change
- severity: should
- rule: When you add or change something that another file lists, update that file in the same PR. New, changed or removed env var: `docs/env_vars.md`, in the table of its app next to its sibling variables. New `Entity.Error` type: `@types` in `apps/entity/lib/entity/error.ex`. New error the API can return: the errors docs in `docs/consumers/default/errors` and the endpoint doc, with the response body. New endpoint or new request payload: a request JSON schema in `docs/consumers/default/schemas/`, linked from the endpoint doc like the other endpoints. New or changed tracking event field: the tracking and analytics docs. New docs page: link it from the docs index, README or related page. Changed value (brand name, config): seeds and test factories. New schema field: the schema tests that list the fields. New table, new index or a field that is not required: `docs/database.md`. Removed schema: the migration that drops its table (`docs/database.md`). When a sibling of the file you touch misses the same companion file (an existing endpoint doc without its request schema), fix it too.
- example:
  ```text
  before: apps/entity/lib/entity/error.ex adds otp_rate_limited, docs/consumers/default/errors unchanged
  after:  the errors docs list otp_rate_limited with its HTTP status and response body
  ```

### R10. Docs and doctest format
- severity: nit
- rule: Put code values in backticks in docs (`true`, `nil`, atoms, field names, modules). Write placeholders in an explicit form like `[CURRENT_DATE]`. Link Shortcut story IDs (`SC-12345`) to the story URL. In doc examples, continue one example with `...>` instead of a new `iex>`, make each example self-contained, and show the relevant output (not a derived value like `length/1`). Add a doctest for a deterministic example. Examples with placeholder output (`{:error, %Error{...}}`) that do not run are the convention: do not ask to make them run.
- example:
  ```elixir
  # before
      iex> {:ok, rooms} = #{inspect(__MODULE__)}.generate(metadata)
      iex> length(rooms)
      1
  # after
      iex> #{inspect(__MODULE__)}.generate(metadata)
      {:ok, [{"John", "Doe"}]}
  ```

### R11. Domain words the project's way
- severity: nit
- rule: Use the project's domain terms with its spelling in comments, `@doc`, docs, type names, log messages and test descriptions: "offer check" (not "offer-check"), "held booking", "assisted booking" (not "agency booking"), "ID", "URL", "ISO" in uppercase, and HTTP header names in their canonical case (`X-Auth-Token`). Do not invent terms ("real customer slice", a `@typep leg` and comments about "a similar leg" of the offer check): use the words the domain already has, or name the thing after what it holds. Write correct English, for example plural subjects with plural verbs.
- example:
  ```elixir
  # before
  # Returns the timeout error and continue the offer-check function in background.
  # after
  # Returns the timeout error and continues executing the offer check function in background.
  ```

### R12. Reference modules with `inspect`
- severity: nit
- see: `documentation-guidelines.md`, "Examples"

### R64. Docs render on GitHub
- severity: should
- rule: A doc in the repository (a Markdown page, a Mermaid diagram) must render on GitHub. In a Mermaid flowchart, a node label that holds a double quote is wrapped in quotes, with `#quot;` for each inner quote: an unquoted `"` inside `[...]`, `{...}` or `(...)` is a parse error, and GitHub draws no diagram at all. When the PR touches a docs page whose diagram does not render, fix it too.
- example:
  ```text
  before: IsExperimentSideB{Is the <br>"Standardizing-taxes-and-fees-for-MOR" <br>experiment on side B?}
  after:  IsExperimentSideB{"Is the <br>#quot;Standardizing-taxes-and-fees-for-MOR#quot; <br>experiment on side B?"}
  ```

## tests-data

### R05. Generate test values with the Factory helpers
- severity: nit
- rule: Generate IDs and other values with the app's `Factory` helpers, the domain one when it exists. In the BoVio API: `Factory.booking_id/0`, `Factory.provider_booking_id/0`, `Factory.payment_id/0`, `Factory.request_id/0`, else `Factory.uuid/0`, `Factory.integer/0`, `Factory.provider_code/0`, `Factory.utc_now/0`, `Factory.naive_utc_now/0`. When the app has no helper for the value, add one to its `Factory`. Do not call `Faker` directly, `Ecto.UUID.generate/0`, `DateTime.utc_now/0`, or write literals, unless the test needs that exact value. When a fixed value is needed, make it realistic: provider codes are 3 uppercase letters, VPA is a gateway and not a provider code, IDs look like real IDs. A generated value has the shape of the real data too: a key that stores a SHA-256 hash is 64 lowercase hex characters, not a UUID. For a new domain format (tax IDs, hashes), add a generator to `Factory`. Bind a generated value to a variable and use the variable in the params and in the expected value.
- example:
  ```elixir
  # before
  @request_id "3d1f0e64-8c0e-4d3a-bdfa-00c7c2c5a01b"
  provider_booking_id = Factory.uuid()
  cache_key: Factory.uuid(),  # the real key is a SHA-256 hex digest
  # after
  request_id = Factory.request_id()
  provider_booking_id = Factory.provider_booking_id()
  cache_key:
    :sha256
    |> :crypto.hash(Factory.uuid())
    |> Base.encode16(case: :lower),
  ```

### R06. Build test data and expected values with factories
- severity: should
- rule: Build input structs and expected values with the existing factories (`Factory.Entity.*`, `Factory.Params.*`, `Factory.Providers.Response.*`), also for nested structs inside factory definitions. Do not write big struct literals, and do not call production builders, parsers, predicates (`CancellationPenalty.free?/1`) or the database to produce the input or the expected value. Do not parse JSON fixtures with production parsers when a factory builds the same struct, and drop the fixtures the factories make useless. Do not use `*_legacy` factories. Search for an existing factory before you add one. Add a variant when a sibling factory module already has the same one (`:hotel_fees_breakdown_local_vat`), but do not add a factory for a single test otherwise: customize an existing one in the test.
- example:
  ```elixir
  # before
  expected_booking = %Entity.Booking{id: booking_id, brand_code: "vio", status: :confirmed, ...}
  cancellation_policy: %Response.CancellationPolicy{description: ""},  # inside a factory
  retail_offer = read_retail_offer("raa_retail_offer_response_merchant_of_record.json")
  # after
  expected_booking = Factory.Entity.Booking.build(:booking, id: booking_id, status: :confirmed)
  cancellation_policy: build(:cancellation_policy, deadline: nil, description: ""),
  retail_offer = Factory.Response.RetailOffer.build(:retail_offer_merchant_of_record)
  ```

### R07. Lean factories and lean factory calls
- severity: nit
- rule: At call sites, pass only the attributes the test depends on (not defaults or IDs the factory already generates), pass plain values for small sub-structures instead of nested factory calls, and use `build_list/3` instead of `[build(...)]`. An attribute the test checks counts as one it depends on: pass it even when it equals the default. In factory definitions, do not reimplement ExMachina (`attrs` params, `Map.pop`, `merge_attributes`) when nothing is derived from the attrs. Set values that tests keep patching as factory defaults, consistent with related factories, and build variants from a base factory. Do not change default values of shared factories. When every production record now has a new field, add it with its production value to the factories of every app that has them (`:brand_config` in each `test/support/factory/`), so the tests run the production path and not the fallback. Call helpers the same way as the rest of the factory file.
- example:
  ```elixir
  # before
  Factory.Entity.Booking.build(:booking, id: Factory.booking_id(), brand_code: "vio")
  [Factory.Entity.Room.build(:room)]
  # after
  Factory.Entity.Booking.build(:booking)
  Factory.Entity.Room.build_list(1, :room)
  ```

## pattern-matching

### R13. Match the struct type wherever a struct is bound
- severity: nit
- see: `coding-guidelines.md`, "Receiving Structs as Function Parameters"

### R14. Clauses and guards instead of conditionals
- severity: nit
- see: `coding-guidelines.md`, "Conditional Logic"

### R15. Main clause first, nil and failure clauses last
- severity: should
- rule: Write the main clause, matching the struct, first and the `nil` or fallback clause last. When the clauses match results (`{:ok, ...}` or `{:error, ...}` arguments), write the happy path clause first and the failure clauses after it, and move a comment that explains a clause together with that clause. In doctests of a function with a `nil` case or of a predicate, show the main or truthy example first. This order is for clauses whose patterns do not overlap: a general clause with no guard comes last (R14).
- example:
  ```elixir
  # before
  defp maybe_chargeable_total(nil), do: nil
  defp maybe_chargeable_total(chargeable_price), do: chargeable_price.chargeable.total
  # after
  defp maybe_chargeable_total(%Entity.Price{} = chargeable_price),
    do: chargeable_price.chargeable.total

  defp maybe_chargeable_total(nil), do: nil
  # before (heads only)
  # A failed pre-book is tracked with the provider error, whatever RAA answered.
  defp check_provider_offer(%Pipeline{} = pipeline, {:error, providers_error}, _resolve_result)
  defp check_provider_offer(%Pipeline{} = pipeline, {:ok, pre_book_response}, {:error, error})
  defp check_provider_offer(%Pipeline{} = pipeline, {:ok, pre_book_response}, {:ok, decision})
  # after
  defp check_provider_offer(%Pipeline{} = pipeline, {:ok, pre_book_response}, {:ok, decision})

  # A failed pre-book is tracked with the provider error, whatever RAA answered.
  defp check_provider_offer(%Pipeline{} = pipeline, {:error, providers_error}, _resolve_result)
  defp check_provider_offer(%Pipeline{} = pipeline, {:ok, pre_book_response}, {:error, error})
  ```

## naming

### R19. Name variables after what they hold
- severity: nit
- rule: Name variables, parameters, fields and atoms after the domain value or struct they hold, in full: `booking_params` for `Params.Booking`, `providers_error` for `Providers.Response.Error` (the main or new type keeps the plain name: `error` for `Entity.Error`), `booking_id` not `id`, `decorated_booking` not `decorated`, `exchange_rate` not `rate`. No generic names (`data`, `info`, `result`, a bare `params` next to other params) and no invented compound names that are not domain terms (`payment_booking`). Name expected values `expected_<thing>`, unless the sibling variables have no prefix. Put the index at the end: `booking_params1`, `booking_params2`. Name a params argument by its role (`extra_params`), not by its type (`params_map`). Error types and process messages say the full thing (`:held_booking_expired`, `:running_after_reduced_timeout`). Reuse the existing name for the same data instead of a synonym (the API contract says `children`, so map an upstream `kids` to it), and end a field that holds an identifier with `Code` (`subBrandCode`). A variable bound to one variant of a family of structs carries the variant in its name, before the family word: `finalization_params` for `Params.BookingFinalization`, `cancellation_params` for `Params.BookingCancellation`, `confirmed_decision` and `rejected_decision` for `Response.RetailOffer.Decision.Confirmed` and `.Rejected`. When the clauses of one `case`, `with ... else` or function bind different structs, each clause names its own: never one name for all of them.
- example:
  ```elixir
  # before
  booking1_params = ...
  expected = expected_offer_check(context)
  # after
  booking_params1 = ...
  expected_offer_check_response = expected_offer_check(context)
  ```

### R20. Function names follow the conventions
- severity: nit
- see: `coding-guidelines.md`, "Naming Conventions"

### R21. No abbreviations
- severity: nit
- see: `coding-guidelines.md`, "Naming Conventions"

## ordering

### R16. Alphabetical order
- severity: nit
- see: `coding-guidelines.md`, "Order of Module Attributes and Directives"

### R60. Private functions in call order
- severity: nit
- rule: Declare private functions in the order the public function calls them: the first one called right after the public function, the last one called at the bottom of the file.
- example:
  ```elixir
  # before
  def finalize(...), do: ... check_availability(...) ... fail_assignment(...)
  defp fail_assignment(...), do: ...      # called last
  defp check_availability(...), do: ...   # called first
  # after
  def finalize(...), do: ... check_availability(...) ... fail_assignment(...)
  defp check_availability(...), do: ...
  defp fail_assignment(...), do: ...
  ```

## architecture

### R22. Put logic in the layer that owns it
- severity: should
- rule: Parse in parser modules, not in event consumers, producers, the SQS consumer, tracking or flow modules with many private struct builders. API processors shape responses with a parser and send plain maps to controllers: do not register Core structs in `ResponseEncoders`, do not put encoding or camelCase serialization in `BoFH.Entity` structs, and keep API presentation out of Core (the API app consumes Core, not the reverse). Keep business flows out of the API too: when a plug or a controller calls several Core modules in order and decides what each failure means, add one Core entry point that runs the whole flow (`BoFH.Core.Affiliates.Authentication.authenticate/1`). The plug then only reads the input, calls it, maps the error to an HTTP status and assigns the result, like `BoFH.APIWeb.Ops.AuthorizePlug` with `BoFH.Core.OTP.AccessToken.validate_support_token/2`. Build Core param structs with a `build` function in their own module. Keep changeset validation in the schema module, and business logic like currency conversion out of tracking. The rules on the fields of an embedded schema go in the `changeset/2` of that schema, which `cast_embed/3` already runs, not in the parent: the rules on adults and child ages belong to `Params.Booking.RoomConfiguration.changeset/2`, not to `Params.Booking.Room`. The error then names the exact field (`rooms[1].guests.adults`), and the format constants stay in the schema that owns them. Write to the database through a `BoFH.Data` function like the existing ones, not with `Repo` from a release or task module, and keep data files with the app whose logic reads them. When a module grows a group of functions for one topic (metadata extraction in the SQS consumer, the transaction that inserts a booking and its partner reference in `BoFH.Data`), move the group to its own module. A business rule that an event producer or consumer computes (the chargeable cancellation that the Ledger bills the partner from) goes to its own Core module with direct tests, and the producer keeps only the mapping to the event; when another caller computes the same rule, both call that module. Name a domain condition (what makes an offer a similar offer) with a predicate or guard in the struct's module, not with an implicit multi-field pattern in a caller. API clients return parsed entity structs for success and error. Follow the structure of the sibling flow (for example, entities built by a parser module, as in customer booking insertion).
- example:
  ```elixir
  # before: the view relies on Entity.PaymentSettings encoding itself in camelCase
  {:ok, %Entity.PaymentSettings{} = payment_settings}
  # after: the processor parses it to a plain map, like Parser.PaymentMethods
  {:ok, Parser.PaymentSettings.parse(payment_settings)}
  ```

### R23. Do not add dependencies a module should not have
- severity: must
- rule: Do not make a module depend on apps or namespaces its responsibility does not need (for example `BoFH.Providers` or `BoFH.Tracking` in a scheduler). `BoFH.Entity` never references `BoFH.Core`, not even in docs. Producers do not depend on consumers: move shared code to a common parent namespace. Do not add new uses of apps planned for removal (`BoFH.Processors`). Keep a module agnostic of who computes its inputs, so do not name callers or upstream modules in it or in its docs.
- example:
  ```elixir
  # before (a producer)
  require BoFH.Core.CRM.Events.Consumer.Common
  # after
  require BoFH.Core.CRM.Events.Common
  ```

### R24. Put new modules in the namespace of their feature
- severity: should
- rule: Place a new module or factory under the namespace of the feature or flow step it belongs to (`BoFH.Core.HeldBooking.Creation`, `.Assignment`, `.Cancellation`; `Factory.HeldBooking`). Prefer an existing namespace over a new top-level one, spell the brand `BoVio`, and avoid names that are easy to confuse across flows. When you rename a module, rename its lib and test files too.
- example:
  ```elixir
  # before
  defmodule BoFH.Core.HeldBooking.Offer do      # offer check of the creation
  defmodule BoFH.Core.HeldBooking.OfferCheck do # offer check of the assignment
  # after
  defmodule BoFH.Core.HeldBooking.Creation.Offer do
  defmodule BoFH.Core.HeldBooking.Assignment.Offer do
  ```

### R25. Core reaches `BoFH.Data` and `BoFH.Tracking` only through their Core namespaces
- severity: must
- see: `core-data-guidelines.md`, "Key Rules"

### R26. Keep shared code agnostic of providers, consumers and flow variants
- severity: must
- rule: No provider-specific parsing or branching in Core. RAA `provider_params` are opaque pre-book metadata, so ask RAA to expose the needed field in the offer check response. Keep a flow variant (for example held booking) self-contained instead of adding skips for it across shared modules like `Offer.Common`. Keep consumer contracts (Checkout links, endpoint payloads) agnostic of internal variants when the solution design says so. A generic builder in a shared module does not carry the wording of one API consumer: `Entity.Error.build_forbidden/1` builds the generic `:forbidden` type, so keep its message generic, or name it for the consumer (`build_affiliates_forbidden/1`).
- example:
  ```elixir
  # before (Core)
  rate_detail_code = parse_rate_detail_code(offer_metadata.provider_params, provider_code)
  # after (RAA exposes the field)
  rate_detail_code = offer_metadata.rate_detail_code
  ```

### R27. One responsibility per function
- severity: should
- see: `anti-patterns.md`, "2. Avoid Absorbing Dependency Resolution into Transformation Functions"

## aliases

### R17. Alias modules, do not write full names
- severity: nit
- rule: Alias modules and call them by the alias in code, specs, `@impl`, module attributes, `expect`/`stub` calls, doctests and tests. Do not write `BoFH.X.Y.fun()` inline. `@behaviour` keeps the full name, because the module layout puts it before the aliases: alias the behaviour after it and use the alias in `@impl`.
- example:
  ```elixir
  # before
  |> BoFH.Core.Test.Assert.json_log(:info, "Booking created", expected_log_entry)
  # after
  alias BoFH.Core.Test.Assert
  # ...
  |> Assert.json_log(:info, "Booking created", expected_log_entry)
  ```

### R18. Alias at the namespace that names the layer
- severity: nit
- see: `coding-guidelines.md`, "Modules"

## tests-assertions

### R28. Assert the whole value
- severity: should
- rule: Assert the complete result with `==` against a full expected value: `assert Subject.fun(args) == {:error, expected_error}`. Do not assert field by field, do not use a pattern-match `assert` unless extra keys are really expected, and do not check only the error type or `%Entity.Error{}`. Assert the exception message, not only its type. For an invalid changeset, assert the whole `changeset.errors` (`assert changeset.errors == [guests: {"is invalid", [validation: :format]}]`), not one option of one error; in an integration test, assert the whole error body, not only that one of the errors names a field. When the value has volatile fields (`inserted_at`, `updated_at`), assert it with `Test.Assert.flexible/3` (`alias BoFH.Test`). Call the subject inside the assertion and keep `) == expected` on the closing line. In persistence tests, assert the stored values, not only that a record exists.
- example:
  ```elixir
  # before
  assert {:error, error} = Subject.check(params)
  assert error.type == :offer_expired
  # after
  expected_error = Factory.Entity.Error.build(:error_offer_expired, provider_code: provider_code)
  assert Subject.check(params) == {:error, expected_error}
  ```

### R29. Mocks: assert the arguments with the shared helpers
- severity: should
- see: `test-guidelines.md`, "What to Test"

### R30. Assert new logs with `Assert.json_log`
- severity: should
- rule: Give every new or changed log entry a test assertion. Assert logs with `Assert.json_log` (or `Assert.log`) from the app's `Test.Assert` module, piping `fn -> ... end |> capture_log() |> Assert.json_log(...)`, not with `=~` substring checks or a `log` variable. `import ExUnit.CaptureLog` and call `capture_log/1`. Assert the log in the test that already runs its scenario: do not add a test that repeats a scenario only to check the log.
- example:
  ```elixir
  # before
  log = capture_log(fn -> Subject.request(params) end)
  assert log =~ "[bovio_payments_error]"
  # after
  fn -> Subject.request(params) end
  |> capture_log()
  |> Assert.json_log(:error, "BoVio Payments request failed", expected_log_entry)
  ```

## process

### R35. TODO with the story that ends it
- severity: should
- rule: Mark transitional or legacy code, follow-ups agreed in review, and parts another story will implement with `# TODO: [SC-<id>] <what>` naming the story that removes or finishes it: a field optional only for backward compatibility, a module that still uses a legacy builder, temporary data, a compensation left for a later story. Do not write "Blocked" in a TODO: create a follow-up story or move the work to the blocker story. Remove a TODO in the change that does it, and do not copy TODOs of archived stories. When the work moves to another story, move its TODOs too: no TODO points to a story that ends with this PR or stack.
- example:
  ```elixir
  # before
  alias BoFH.Core.LegacyFulfillmentDateBuilder
  # after
  # TODO: [SC-123456] Use BoFH.Core.FulfillmentDateBuilder.
  alias BoFH.Core.LegacyFulfillmentDateBuilder
  ```

### R59. Follow the solution design and the story
- severity: must
- rule: Implement what the solution design and the story define, with the names they give to events, modules and fields. Do not add or change behavior they do not define (new fields, other values) without agreeing first, and do not transform data more than they say: when the story decodes one key, do not decode every value. This includes failure handling: when the design says a failed step logs a warning and continues, the code must not raise there; align the code or the design. When the story and the solution design disagree, the solution design wins. When the code must differ from the story, show the evidence (a real provider response, a codebase convention) and update the story with the code.
- example:
  ```elixir
  # before
  implement_flexible BoVio.Events.Rebookings.ProviderBookingRebookFailed do
  provider_params: Map.new(provider_params, &decode_provider_param/1)  # decodes every value
  # after (the name in the solution design, the decode the story defines)
  implement_flexible BoVio.Events.Rebookings.ProviderBookingRebookingFailed do
  provider_params: decode_exclusive_deal(provider_params)
  ```

## tests-coverage

### R37. Cover every new path with unit tests
- severity: must
- rule: Add unit tests for every new module, public function, clause and branch, including each error a collaborator call can return (not found, update failed), raises, `nil` and empty (`""`) inputs, already-done states and new log entries. Test each value the story names (a result the change must keep), each request variant an endpoint accepts (a query param like `?lookup_by=affiliate_reference_id`), each retry path of a client (throttling then success, not only 5xx then success) and each error code the client reads from an answer body. For a clause with several conditions, add one test per condition, with the other conditions met, so that removing one condition fails a test. For a function that combines the items of a list argument (`Enum.flat_map/2`, `Enum.reduce/3`), add a test with two or more items and one with none. Give each new `defdelegate` a delegation test, like its siblings, and each changed function of a module a test, also when the file had none for it. Assert the output of each branch, not only that it returns `:ok`; doctests do not replace these tests, also when the order of the clauses decides the result. For side work (R61), test each failure (an error, a raise, a timeout, the task limit) and assert that the main response stays the same. For a branch that depends on a process message, `send(self(), message)` before calling the subject. When a change cannot be unit tested, add a code comment that says why and links the follow-up story.

### R38. Integration and E2E tests for flow changes
- severity: should
- rule: When a change alters booking-flow behavior (statuses, offer check, booking creation, finalization) and the flow already has integration or E2E tests, add or update them in `apps/api/integration/`, or plan them in a follow-up story. When a new flow behind an endpoint has an integration test only for an early failure, and the unit tests mock each side, add one that runs the success path end to end with the real data layer (for a cache: the miss, the write and the hit).
- example:
  ```text
  before: Booking.ChargeLater.Setup now sets status :error, apps/api/integration unchanged
  after:  an E2E step asserts the booking status after the failed setup, or a story is linked
  ```

## simplification

### R31. Delete what the change made useless or what does nothing
- severity: should
- rule: Remove functions, parameters, types and aliases the change left unused (no compiler warnings), and call the replacement instead. Do not add wrappers that only delegate, reorder arguments or return a constant: call the target directly. A `BoFH.Core.Data.*` function that delegates to `BoFH.Data.Entity` is not such a wrapper: it is the only way Core reaches the data app, so keep it (`defdelegate`). Do not add code that does nothing: a `List.wrap/1` on a field that is always a list, or a migration whose `alter table` changes no index (DynamoDB has no schema for the attributes that are not keys, so `Ecto.Adapters.DynamoDB` sends no request for it). Do not make a function public before a caller needs it. Make a parameter required when every caller passes it.
- example:
  ```elixir
  # before
  def track_rebooking(%Entity.Booking{} = booking), do: track_rebooking_created(booking)
  # after: callers call track_rebooking_created/1 and the wrapper is gone
  ```

### R32. Collapse redundant clauses and branches
- severity: should
- rule: Remove branches the general path already handles (an empty-list check before `in`), `case` clauses that return the matched error unchanged (use `with`), and fallback clauses that return the same value (merge them, or use an `in` guard). Omit fields set to `nil` in attrs maps when `nil` is the default.
- example:
  ```elixir
  # before
  defp delete_offer?(operation, %Entity.Error{} = error)
       when operation == :check_offer and error.type == :offer_expired,
       do: true

  defp delete_offer?(operation, %Entity.Error{} = error)
       when operation == :check_offer and error.type == :provider_pre_book,
       do: true
  # after
  defp delete_offer?(operation, %Entity.Error{} = error)
       when operation == :check_offer and error.type in ~w(offer_expired provider_pre_book)a,
       do: true
  ```

### R33. Flat control flow
- severity: should
- see: `anti-patterns.md`, "3. Avoid Nested Conditionals"

### R34. Lean Sage steps
- severity: should
- rule: In Sage transactions, build data used by one step inside that step, do not pass constants through execute attributes just to read them back, merge steps that cannot fail (like tracking) into one, trigger side effects like telemetry from compensations the same way tracking is done, and bind `effects_so_far` values to meaningful names in the function head.
- example:
  ```elixir
  # before
  Events.BookingEventProducer.send_customer_booking_confirmed(
    effects_so_far.fetch_latest_in_booking_trail,
    effects_so_far.update_booking_statuses,
    effects_so_far.update_original_booking
  )
  # after
  defp send_customer_booking_confirmed_event(
         %{
           fetch_latest_in_booking_trail: booking_before,
           update_booking_statuses: booking_after,
           update_original_booking: original_booking
         },
         _execute_attrs
       ) do
    Events.BookingEventProducer.send_customer_booking_confirmed(
      booking_before,
      booking_after,
      original_booking
    )

    {:ok, :ok}
  end
  ```

## idioms

### R41. Use the direct idiom
- severity: nit
- rule: Update structs with `%{struct | key: value}`, not `%Module{struct | ...}`. Use `Map.put/3` for one key (not `Map.merge/2` with a one-key map), `put_in/2` for nested updates, `is_struct/2` in `defguard` definitions, the capture operator for one-call anonymous functions (also inside `Enum.*`), interpolation instead of `<>` or `Enum.join` for fixed-shape strings, one `Enum` pass instead of `map` then `map` or `each`, and `if condition, do: a, else: b` for a simple two-value choice. Write a condition with positive comparisons, not as negations joined with `and` or `or`: a range check is `Decimal.gte?(amount, minimum) and Decimal.lte?(amount, maximum)`, not `not Decimal.lt?(amount, minimum) and not Decimal.gt?(amount, maximum)`.
- example:
  ```elixir
  # before
  %Entity.Room{room | offer: offer}
  Map.merge(offer_check, %{is_after_timeout: true})
  Enum.map(prices, fn %Providers.Response.Price{} = price -> Miss.Map.from_nested_struct(price, opts) end)
  # after
  %{room | offer: offer}
  Map.put(offer_check, :is_after_timeout, true)
  Enum.map(prices, &Miss.Map.from_nested_struct(&1, opts))
  ```

### R42. Inline single-use values, pipe instead of nesting
- severity: nit
- rule: Inline temporary variables and module attributes that are used once (also the list a `for` iterates), and pass a built value straight into the next call. Use one approach in a module: a literal at the place of use for a value used once (a content type, a regex, a digest), and an attribute for a value used more than once. A constant that repeats in the guards of several functions (`when pipeline_module in [Booking.Check.Pipeline, Offer.Pipeline]`) becomes one module attribute (`@pipeline_modules`) in each module that uses it. When a call is the first argument of another call, write a pipe: `f(g(x), y)` becomes `x |> g() |> f(y)`, already at two calls. Do not nest three or more calls in other places either: use a pipe, a variable or a helper. Do not update a struct inside the argument of a call (`f(%{params | key: value})`): build and update the value first, as a pipe with one step per call. A map literal passed as an argument is fine. Break a pipe into one line per call, also when it fits on one line, and start it with the bare first value.
- example:
  ```elixir
  # before
  raw_params = %{...}
  {:ok, %Providers.Params.Booking{} = booking_params} = Providers.Params.Booking.build(raw_params)
  # after
  {:ok, %Providers.Params.Booking{} = booking_params} = Providers.Params.Booking.build(%{...})
  # before
  def log(cause, metadata), do: Common.Logger.error(message(cause), metadata)
  origin_host = conn |> get_origin() |> extract_host()
  # after
  def log(cause, metadata) do
    cause
    |> message()
    |> Common.Logger.error(metadata)
  end

  origin_host =
    conn
    |> get_origin()
    |> extract_host()
  # before
  %Params.BookingInitialization{} =
    initialization_params =
    Params.BookingInitialization.build(booking_creation_params, pre_book_response)

  maybe_decorate_merchant_of_record_pre_book_offer(%{
    initialization_params
    | from_retail_offer: true
  })
  # after
  booking_creation_params
  |> Params.BookingInitialization.build(pre_book_response)
  |> Map.put(:from_retail_offer, true)
  |> maybe_decorate_merchant_of_record_pre_book_offer()
  ```

### R43. `~w` sigil for fixed lists
- severity: nit
- see: `coding-guidelines.md`, "Creating Lists of Fixed Values"

## correctness

### R44. Carry flow values forward, and use the right booking ID
- severity: must
- rule: Reuse the values an earlier step produced or fixed (provider booking ID, request ID, brand, sub-brand, guest configuration) instead of generating, hard-coding or accepting them again later. Flow-wide context comes once at offer check and lives in the booking flow metadata, so booking creation must not override it. Read a value the booking already stores (the chargeable-to-GBV exchange rate in its `currency_info`) instead of calling an external service again from a later step: the new call adds a wait and a new way to fail, and the steps of one booking can get different values. Call the service only when the stored value is missing. Keep placeholder values in one place. In rebooking flows, check that each step uses the intended booking (original or latest in the trail), comment it when it is not obvious, and test with different `booking_id` and `original_booking_id`.
- example:
  ```elixir
  # before
  request_id: "00000000-0000-0000-0000-000000000000",
  # after (generated when the command event was received)
  request_id: metadata.request_id,
  ```

### R45. A side effect returns what it received
- severity: should
- rule: When a function only adds a side effect (tracking, logging, scheduling), run it and return the received value explicitly. Do not build the return value from the side-effect call, do not rebuild it with `tap`/`then`, and do not rely on the side-effect call to return what the `@spec` promises.
- example:
  ```elixir
  # before
  defp maybe_track_after_timeout({:error, %Offer.Pipeline{} = pipeline}),
    do: {:error, track_errored_with_after_timeout_flag(pipeline)}
  # after
  defp maybe_track_after_timeout({:error, %Offer.Pipeline{} = pipeline} = result) do
    track_errored_with_after_timeout_flag(pipeline)
    result
  end
  ```

### R46. Dot access for known keys
- severity: should
- rule: Read struct fields and keys that must exist with `value.key`. `value[:key]` on a struct is a bug, because structs do not implement Access. Keep brackets for optional map keys, and do not wrap plain field access in `get_in/1`.
- example:
  ```elixir
  # before
  provider_cancellation_penalty_amount: applicable_cancellation_penalty[:amount],
  # after
  provider_cancellation_penalty_amount: applicable_cancellation_penalty.amount,
  ```

### R47. Mask personal data with a fixed width
- severity: must
- rule: Mask personal data (emails, names) with a fixed-width mask that hides the original length and characters, and keep the masking in its own module with tests.
- example:
  ```elixir
  # before
  2 -> "#{String.first(local)}*#{String.last(local)}"
  # after (every length)
  "#{String.first(local)}***#{String.last(local)}"
  ```

### R58. Keep sibling flows in step
- severity: must
- rule: When you add a variant of an existing flow (a held booking consumer next to the regular one), list the steps of the sibling flow (tracking and other events, double booking prevention, compensations like the payment cancellation) and check each one in the variant. When you change a flow or a shared function, check whether the sibling flows need the same change. Each step left out is either intended (say why in a comment, R08) or deferred (`# TODO: [SC-<id>]`, R35). A value for all variants (merchant of record and assisted offers, first checks and re-checks) comes from a signal that every variant carries: only merchant of record re-checks set `original_net_price`, so an `is_recheck` flag derived from it is always `false` for an assisted re-check. A variant that calls the same service as its sibling sends it the same data in the same case, or says why it differs: on a similar offer, the offer check shadow sends RAA Resolve the similar offer's own metadata, so a booking creation shadow that sends a provider offer built from the anchored metadata (with the net price of the offer it replaced) must check that v3 booking creation will send that same provider offer.
- example:
  ```elixir
  # before (held booking consumer)
  |> SageShared.run(&finalize_assignment/2)
  |> SageShared.run(&send_booking_confirmation/2)
  # after (like the regular payment_authorized consumer, or a comment says why not)
  |> SageShared.run(&finalize_assignment/2, &Compensations.request_payment_cancellation!/3)
  |> SageShared.run(&send_booking_confirmation/2)
  |> SageShared.run(&prevent_double_bookings/2)
  ```

### R62. Compare `Decimal` values with `Decimal.equal?/2`
- severity: must
- rule: In lib code, compare `Decimal` amounts with `Decimal.equal?/2`, not with `==` or `!=`. These operators compare the struct fields one by one (sign, coefficient and exponent), so two equal amounts can look different: `Decimal.round/3` keeps a negative zero, and `-0.00 != 0.00` is `true`. Add a test for the edge case.
- example:
  ```elixir
  # before
  v2_offer_check_amount != raa_resolve_amount
  # after
  not Decimal.equal?(v2_offer_check_amount, raa_resolve_amount)
  ```

### R63. Match what the external service really answers
- severity: must
- rule: Before you match on the error codes, statuses or body fields of an external service, check them against its docs, its official SDKs or a real answer, and link the source in the PR. When the service uses more than one code for the same case, match all of them: AWS STS uses the AWS Query protocol and answers `Throttling`, not `ThrottlingException`, and botocore treats both codes as throttling. Add a test for each code. When the solution design names the wrong code, fix the design too.
- example:
  ```elixir
  # before
  @throttling_error_code "ThrottlingException"
  # after (STS answers Throttling; botocore treats both codes as throttling)
  @throttling_error_codes ~w(Throttling ThrottlingException)
  ```

## formatting

### R39. Layout: one line when it fits, no stray blank lines
- severity: nit
- see: `documentation-guidelines.md`, "Style"

### R40. `, do:` for one-expression functions
- severity: nit
- see: `coding-guidelines.md`, "Single Line Functions"

## consistency

### R51. Reuse before you add
- severity: should
- see: `anti-patterns.md`, "5. Prefer Named Helpers Over Inline Lookups"

### R52. Match the siblings
- severity: should
- rule: Write new code the way the code around it does: the same field access style (`params["key"]` or `Map.get`), the same nil handling (guard or pattern), the same argument shape (pass the ID, not the whole struct, when siblings do), the same helpers and structure across implementations of one behaviour, and the same naming pattern (a timeout env var without `_MS` when the other timeout vars have none). A new table uses the attribute names of the tables that do the same job: a DynamoDB TTL attribute is `ttl`, an integer Unix timestamp, while `expires_at` is a date and time in this codebase. A new HTTP client is configured like its siblings: retries and timeout read from env vars with defaults in `config/runtime.exs` (like `CORE_BOVIO_PAYMENTS_MAX_RETRIES` and `CORE_BOVIO_PAYMENTS_TIMEOUT`), not fixed in `config/config.exs`. Name a module after the role modules like it have in the codebase: an `Adapter` is an implementation behind a `@behaviour`, and a module of pure `to_*` transformations is a `Parser` (`RetailOffer.Shadow.Parser`). In API responses, keep the format of the existing contract: enum values in snake_case, like every other enum value. A new docs page takes the name pattern of its siblings in its file name, its title and its schema files: `bookings_otp_request.md` next to `bookings.md` with the title `Bookings OTP request`, and `booking_otp_request.md` with the title `Booking OTP request` and the schema `booking_otp_request.json`.
- example:
  ```elixir
  # before
  request_id: Map.get(params, "request_id")
  defmodule BoFH.Core.RetailOffer.Adapter do  # no @behaviour, only to_* functions
  alter table(:caller_identity_cache, options: [ttl_attribute: "expires_at"]) do
  # after (like the other fields of this function, like RetailOffer.Shadow.Parser, like the other TTL tables)
  request_id: params["request_id"]
  defmodule BoFH.Core.RetailOffer.Parser do
  alter table(:caller_identity_cache, options: [ttl_attribute: "ttl"]) do
  ```

## typespecs

### R48. Precise specs with the project types
- severity: should
- see: `type-specification-guidelines.md`, "2. Analyze Actual Return Types from Execution Paths"

### R49. One `@spec` per input shape
- severity: should
- rule: When the output type follows the input type (`nil` gives `nil`), write one `@spec` per shape instead of a union on both sides. Merge specs when the outputs are the same.
- example:
  ```elixir
  # before
  @spec maybe_to_utc_datetime(DateTime.t() | nil) :: DateTime.t() | nil
  # after
  @spec maybe_to_utc_datetime(DateTime.t()) :: DateTime.t()
  @spec maybe_to_utc_datetime(nil) :: nil
  ```

### R50. Type definitions
- severity: nit
- rule: Use `@type`, not `@typep`, for types used in public specs or docs, and add a `@typedoc` to new public types and `typedstruct` blocks. In TypedStruct, do not add `| nil` to fields that are not enforced (TypedStruct adds it), and when most fields are not enforced, set `enforce: false` for the struct instead of per field. Define a `@type` with its keys for a map with a fixed shape that others depend on (a log record that Datadog queries read), and use it in the spec instead of `map()`.
- example:
  ```elixir
  # before
  typedstruct do
    field :psp_publishable_key, String.t() | nil
  end
  # after
  typedstruct do
    @typedoc "Payment settings."

    field :psp_publishable_key, String.t()
  end
  ```

## error-handling

### R53. Return `Entity.Error`, built by the converter
- severity: should
- rule: A function whose spec promises `Entity.Error` must not return the legacy `Providers.Response.Error`. Convert with `BoFH.Core.Response.ErrorConverter.to_entity/1` instead of building the struct by hand, and keep the underlying reason (for example `reason` in the details). When you map one error to another, forward the original details instead of a fixed value, so the layer that owns them decides. In API processors, parse the entity error to the API error map like the sibling functions do.
- example:
  ```elixir
  # before
  defp to_entity_error(%Providers.Response.Error{} = error),
    do: Entity.Error.build(error.type, error.message, error.details, error.provider_code)
  # after
  ErrorConverter.to_entity(providers_error)
  ```

### R54. Make failure explicit in the contract
- severity: should
- rule: A function that can fail returns `{:ok, value}` on success, not a bare struct next to `:error`. A function that raises on invalid input or on a failed step ends with `!` (and so do the functions that call it without rescuing), and raises `ArgumentError` with a clear message, not a `FunctionClauseError`. When the doc promises an error for an invalid input (a component config from a profile that is not a map), add the clause that returns it, so the request does not answer 500 with a `FunctionClauseError`. The same holds for the answers of an external service: a status the client does not match (a 3xx, another 2xx) and a body that is not the expected shape return an `Entity.Error`, not a crash from a hard match (`{:ok, _} =`) or a `!` function (`List.keyfind!/3`). Test each of these answers. Do not silently accept `nil` for a value that must be present: raise or return an error. Do not add a fallback or a test for a failure the contract rules out: a missing value that the request schema requires, or a raise from a collaborator that cannot raise (a mock of `BoFH.Core.GenericGeneratorImpl.generate_id/0` made to raise, while it delegates to `Ecto.UUID.generate/0`, which does not raise). Such a test runs no code of the change, only the framework's error answer: remove it.
- example:
  ```elixir
  # before
  @type result :: CRM.Events.Schema.BookingCustomObject.t() | :error
  # after
  @type result :: {:ok, CRM.Events.Schema.BookingCustomObject.t()} | :error
  ```

### R55. Messages say exactly what happened
- severity: should
- rule: Error and log messages state the exact condition or missing data, match the error type (`:held_booking_expired` goes with "Held booking expired"), and use the right number and operation.
- example:
  ```elixir
  # before
  raise ArgumentError, "Finalization aborted! booking in inconsistent state"
  # after
  raise ArgumentError, "Finalization aborted! The booking has no net rates price"
  ```

### R61. Side work never breaks the main flow
- severity: must
- rule: Work that only observes the main flow (a shadow call, tracking, building a log entry) must never change the main response or crash the process that runs it. Make the entry point of that work always return `:ok`: rescue errors, catch exits, and log a warning with the IDs or tokens that find the request. Do the same inside the task that runs the work, so a raise does not lose the record the work must write. Make log-building code unable to raise for any input it accepts: run the conversions inside the `rescue`, or send terms it cannot convert to the `inspect/1` fallback. Test the failure cases (R37).
- example:
  ```elixir
  # before (inside the check task that the request waits for)
  pipeline
  |> run_check_steps()
  |> tap(&RetailOffer.Shadow.maybe_start/1)
  # after: maybe_start/1 always returns :ok
  def maybe_start(%Offer.Pipeline{} = pipeline) do
    start_task(pipeline)
  rescue
    exception -> log_start_failure(pipeline, Exception.message(exception))
  catch
    :exit, reason -> log_start_failure(pipeline, inspect(reason))
  end
  # log_start_failure/2 logs a warning with the tokens and returns :ok
  ```

## logging

### R56. Log like the existing flow
- severity: should
- rule: Mirror the logs of the equivalent existing flow: message wording, metadata keys (`error:`, `booking_id`), Logger metadata and info entries, and do not drop silently an error the sibling flow logs. Log a warning, not info, with the IDs and the compared values when a check rejects a request. Log a warning with the booking ID when a mismatch (a penalty in another currency than the price) makes the code fall back to a value that hides a business problem (a chargeable cancellation of zero, so the partner is billed the full price). Include the error reason in failure logs, and the diagnostic context the observability guidelines require (for example the attempt number). Every path that logs the same reason carries the same context: a body that `Tesla.Middleware.JSON` cannot decode loses the response, so it must still log the `status` and `content_type` that the other unexpected answers log (decode in the client instead, or test the reduced metadata on purpose). Log an error once, not again in the caller. Write messages as sentences that start with a capital letter, in plain domain words, not snake_case or module names. Name the metadata keys of one entry on one pattern (all prefixed, or all plain field names).
- example:
  ```elixir
  # before
  if booking.brand_code == params["brand_code"], do: :ok, else: {:error, booking_not_found_error}
  Common.Logger.warning("similar_offer task crashed", ...)
  # after (before returning the error)
  Common.Logger.warning("Booking brand code mismatch",
    booking_brand_code: booking.brand_code,
    booking_id: booking.id,
    params_brand_code: params["brand_code"]
  )
  Common.Logger.warning("Similar offer task crashed", ...)
  ```

### R57. Log through the logger of the project
- severity: should
- rule: Log with structured metadata through the logger of the project: `BoFH.Common.Logger` in the BoVio API, and elsewhere the logger the sibling modules use (often `MetaLogger`). In the BoVio API, never call `MetaLogger` directly. Never hand-built JSON, values interpolated in the message, or `inspect/1` strings as metadata values when the value can be logged as JSON.
