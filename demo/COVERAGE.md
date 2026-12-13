# Feature coverage

Every public feature of Servus, in every form it takes, with the file in this
app that uses it and the spec example that proves it. The demo is complete
when no row is missing either one.

Paths are relative to `demo/`. "Proven by" names a spec file and the example
in it. Where a form has no place in app code (a matcher, a declaration error,
a setting the app keeps at one value), the cell says why.

`spec/coverage_matrix_spec.rb` fails if a file named here does not exist.


## Services, guards, resolvers, logging and config

### Servus::Base — calling and outcomes

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `.call(**args)` | keyword arguments | every service, e.g. `app/services/treasury/transfer_gold/service.rb` | `spec/services/treasury/transfer_gold_spec.rb` › "returns a completed Response" |
| `.call` | an argument left out takes its schema `default` | `app/services/ravens/dispatch_message/service.rb` (`destination`) | `spec/services/ravens/dispatch_message_spec.rb` › "sends a raven to the default destination" |
| `complete` | with a Hash | `app/services/treasury/transfer_gold/service.rb` | `spec/services/treasury/transfer_gold_spec.rb` › "exposes result data by method and by key" |
| `complete` | explicit `complete(nil)` | `app/services/citadel/summon_maester/service.rb` | `spec/services/citadel/summon_maester_spec.rb` › "has nil data" |
| `complete` | no argument | `app/services/ledger/seal_vault/service.rb` | `spec/services/ledger/seal_vault_spec.rb` › "completes with no data" |
| `decline` | full code | `app/services/citadel/consult_records/service.rb` | `spec/services/citadel/consult_records_spec.rb` › "declines with citadel.vault_sealed for a sealed vault" |
| `decline` | code + `data:` | `app/services/ledger/record_entry/service.rb` | `spec/services/ledger/record_entry_spec.rb` › "carries its data on the reason" |
| `decline` | ends the service where it is called, with no `return` | `app/services/citadel/consult_records/service.rb` (`citadel.stacks_forbidden`) | `spec/services/citadel/consult_records_spec.rb` › "declines with citadel.stacks_forbidden for the forbidden stacks" |
| `decline` | no data: the catalog message as written | `app/services/ravens/broadcast_decree/service.rb` (`ravens.no_recipients`) | `spec/services/ravens/broadcast_decree_spec.rb` › "declines when no house is left to hear it" |
| `decline` | code + `message:` | `app/services/iron_bank/loans/request/service.rb` | `spec/services/iron_bank/loans/request_spec.rb` › "is the one given to decline, when there is one" |
| `decline` | ends the service from a private method | `app/services/treasury/transfer_gold/service.rb` (`refuse_attainted_house!`), `app/services/iron_bank/loans/request/service.rb` (`refuse_loan`) | `spec/services/treasury/transfer_gold_spec.rb` › "declines with the catalog code"; `spec/services/iron_bank/loans/request_spec.rb` › "is the one given to decline, when there is one" |
| `error!` | raises `Servus::Error` | `app/services/ravens/dispatch_message/service.rb` | `spec/services/ravens/dispatch_message_spec.rb` › "raises Servus::Error", "carries the declined response and its reason, without data" |
| `stream` | block writing values | `app/services/ledger/stream_entries/service.rb` | `spec/services/ledger/stream_entries_spec.rb` › "yields each value the service wrote" |
| `stream_validation` | per-service mode (`:all`) | `app/services/ledger/stream_entries/service.rb` | `spec/config/servus_config_spec.rb` › "is overridden per service with stream_validation" |
| `Response` | `completed?` / `declined?` / `data` / `reason` | every caller, e.g. `app/services/iron_bank/collect_debt/service.rb` | `spec/services/iron_bank/collect_debt_spec.rb` › "completes when built with data", "declines when built with a reason" |
| `Response#data` | nil on a decline | `app/services/citadel/consult_records/service.rb` | `spec/services/citadel/consult_records_spec.rb` › "declines with citadel.vault_sealed for a sealed vault" |
| Composing services | call each, return a declined response as its own | `app/services/iron_bank/collect_debt/service.rb` | `spec/services/iron_bank/collect_debt_spec.rb` › "passes each step's data to the next", "returns that step's decline as its own", "runs none of the steps after it" |
| Arguments from the schema | a subclass with no schema takes its parent's arguments | `app/services/proving/services/muster_host/service.rb` | `spec/services/proving/services/arguments_spec.rb` › "gives a subclass with no schema its parent's arguments" |
| Arguments from the schema | a subclass's own schema replaces the parent's; the parent's arguments are refused | `app/services/proving/services/lay_siege/service.rb` | same › "no longer takes the parent's arguments it does not list", "has no reader for them" |
| Arguments from the schema | the whole schema a `$ref` to a fragment | `app/services/proving/services/herald_house/service.rb` | same › "takes the fragment's properties as its arguments", "applies the fragment's required list" |
| Arguments from the schema | `default` beside a `$ref`; `default` inside a fragment | `app/services/proving/services/lay_siege/service.rb` | same › "takes the default from beside the $ref", "takes a default written in the fragment itself" |
| Arguments from the schema | a mutable default `[]` / `{}` copied per call and per thread | `app/services/proving/services/campaign_service.rb` | same › "is not shared between calls", "is not shared between threads either" |
| Arguments from the schema | an explicit `nil` is not replaced by the default | none: a caller's choice | same › "is not used for an argument passed as nil" |
| Arguments from the schema | no schema, or no properties: no arguments | none: a caller's bug | same › "refuses any argument with ArgumentError", "takes no arguments either" |
| Arguments from the schema | `additionalProperties: false` refuses first | none: a caller's bug | same › "is a validation error when the schema forbids additional properties" |
| Arguments from the schema | properties inside `allOf` are not arguments | none: a declaration to avoid | same › "does not read properties from inside allOf" |
| Readers | defined on the first call, private, safe under concurrent first calls | every service | same › "defines the readers the first time the service is called, not when it loads", "builds every reader when the first calls come from many threads at once" |
| Readers | the service's own method wins | `app/services/proving/services/herald_house/service.rb` (`name`) | same › "keeps the service's own method, and the variable holds the argument" |
| Readers | a public `Object` name, a Servus name or a non-Ruby name refused; a private `Kernel` name replaced | none: declaration errors | same › "refuses a property that would replace a public method every object has", "refuses a property that would replace a method Servus gives every service", "refuses a property that is not a Ruby name", "lets a property take the name of a private Kernel method, which the reader replaces" |
| `InitializerDefinedError` | a Dry::Initializer-style module (extend, include, prepend); inherited; after validation; not rescued | none: declaration errors | same › "is refused, naming the module the initialize is in", "is refused for every subclass of a base that has it", "is refused when prepended as well", "comes after the arguments are checked", "is not turned into a decline by a rescue_from StandardError" |
| `decline` | ends from inside a block: `ensure` runs, `rescue` does not | none: control flow | `spec/services/proving/services/outcomes_spec.rb` › "ends the service from inside a block, running ensure but not rescue" |
| `decline` | a group, a kind or a short code refused; a String code accepted | none: caller bugs | same › "refuses a group in decline", "refuses a kind in decline, and says it is a kind", "takes a code given as a String" |
| `decline` | `message:` is not interpolated | none | same › "is not filled from the data when given with message:" |
| Transactions | `decline` commits (`transaction`, `with_lock`); `ActiveRecord::Rollback` before it undoes | none: the documented pitfall | `spec/services/proving/services/transactions_and_composition_spec.rb` › "commits what was written before it", "commits inside with_lock as well" |
| Transactions | `error!` / `RecordInvalid` roll back; `rescue_from` then declines | `app/services/proving/services/pay_tithe/service.rb` | same › "rolls back both writes", "rolls back the credit already written" |
| Transactions | `requires_new` inside a caller's transaction | `app/services/proving/services/pay_tithe/service.rb` | same › "rolls back its own writes inside a caller's transaction, which carries on", "would leak the credit into a caller's transaction without requires_new" |
| Composing services | all-or-nothing in one transaction; the very response passed through; `error!` passes through; the outer decline schema checks it | `app/services/proving/services/collect_tithes/service.rb` | same › "rolls back the tithes already paid", "returns the very response PayTithe returned", "rolls everything back", "is checked against the composing service's decline schema" |

### DataObject (`result.data`)

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| Method access | top-level key | `app/services/citadel/consult_records/service.rb` (builds the nested result) | `spec/services/citadel/consult_records_spec.rb` › "reads a key as a method" |
| Method access | nested Hash | same | same › "reads nested hashes the same way" |
| Method access | Hashes inside an Array | same | same › "wraps the hashes inside an array" |
| Hash delegation | `[]`, `keys`, `to_h`, `dig` | same | same › "still answers as the Hash it wraps" |
| `respond_to?` | present and absent key | same | same › "knows which keys it has" |
| Missing key | `NoMethodError` | same | same › "raises NoMethodError for a key it does not have" |

### The `schema` macro

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `schema` | `arguments:` only | `app/services/ledger/seal_vault/service.rb` | `spec/services/schema_declaration_spec.rb` › "is nil for a kind the service did not declare" |
| `schema` | `arguments:` + `result:` in one call | `app/services/treasury/open_vault/service.rb` | `spec/services/treasury/open_vault_spec.rb` › "declared both in one call to schema" |
| `schema` | one kind per call, called twice | `app/services/citadel/archive_service.rb` | `spec/services/schema_declaration_spec.rb` › "keeps the kinds declared by earlier calls" |
| `schema` | `decline:` describes the reason: a `code` enum, and data rules per code with `if`/`then` | `app/services/iron_bank/loans/request/service.rb` | `spec/services/iron_bank/loans/request_spec.rb` › "is refused when it breaks the service's decline schema", "is refused for a code the decline schema does not list", "lets through a listed shared decline that carries no house" |
| `schema` | `stream:` | `app/services/ledger/stream_entries/service.rb` | `spec/services/schema_declaration_spec.rb` › "reads a stream schema" |
| `schema` | Symbol keys and String keys mixed | every service schema (symbol outer keys, string inner keys) | `spec/services/schema_declaration_spec.rb` › "reads Symbol and String keys alike" |
| Inheritance | subclass inherits every schema | `app/services/citadel/count_ravens/service.rb` | `spec/services/citadel/archive_services_spec.rb` › "inherits both schemas untouched", "validates against the inherited arguments schema" |
| Override | subclass replaces one kind, keeps the other | `app/services/citadel/assess_standing/service.rb` | same › "replaces the result schema and keeps the arguments schema", "leaves the parent's schema as it was" |
| `schema_for` | `:arguments`, `:result` | `app/services/treasury/open_vault/service.rb` | `spec/services/schema_declaration_spec.rb` › "reads an arguments and a result schema" |
| `schema_for` | nil when undeclared | `app/services/citadel/consult_records/service.rb` | `spec/services/citadel/consult_records_spec.rb` › "has no result schema" |
| `schema_for` | `:decline` | `app/services/iron_bank/loans/request/service.rb` | `spec/services/schema_declaration_spec.rb` › "reads a decline schema" |
| `schema_for` | `:stream` | `app/services/ledger/stream_entries/service.rb` | same › "reads a stream schema" |
| Argument validation | invalid arguments raise | every service | `spec/services/treasury/transfer_gold_spec.rb` › "raises when an argument is the wrong type"; `spec/services/treasury/open_vault_spec.rb` › "refuses a sponsor that is not a name" |
| Arguments from the schema | each property set, and read through a private reader | every service, e.g. `app/services/ravens/dispatch_message/service.rb` | `spec/services/ravens/dispatch_message_spec.rb` › "reads each argument through a private reader" |
| Arguments from the schema | an argument the schema does not list raises `ArgumentError` | none: it is a caller bug | `spec/services/ravens/dispatch_message_spec.rb` › "raises ArgumentError for an argument its schema does not list" |
| Arguments from the schema | a handwritten `initialize` raises `Servus::InitializerDefinedError` | none: no service writes one | `spec/errors/exceptions_spec.rb` — "is raised for a service that defines initialize" |
| `schema result:` | draft-07 `if` / `then` / `else` | `app/services/proving/services/claim_throne/service.rb`, `app/services/proving/services/herald_house/service.rb` | `spec/services/proving/services/outcomes_spec.rb` › "raises InvalidResultError for a result that breaks the then branch", "raises InvalidResultError for a result that breaks the else branch" |
| `schema decline:` | `if` / `then` stricter than the catalog | `app/services/proving/services/claim_throne/service.rb` | same › "refuses a contested claim the catalog allows but the service's schema does not" |

### rescue_from

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `rescue_from` | one class, `use:` a code | `app/services/application_service.rb` | `spec/errors/rescue_from_spec.rb` › "declines with the code, and the kind and message of its entry" |
| `rescue_from` | `use:` a code of another kind (`upstream_timeout`, kind `timeout`) | `app/services/application_service.rb` | `spec/errors/rescue_from_spec.rb` › "declines with the code, of its entry's kind", "is answered with the status this app gives the kind" |
| `rescue_from` | `use:` a kind refused | none: a kind is not a code, and the declaration raises when it is used | `spec/errors/rescue_from_spec.rb` › "refuses a kind in the code's place" |
| `rescue_from` | several classes in one declaration | `app/services/application_service.rb` (`Timeout::Error, ActiveRecord::LockWaitTimeout` → `upstream_timeout`) | `spec/services/citadel/archive_services_spec.rb` › "inherits a declaration that covers several exceptions" |
| `rescue_from` | block form | `app/services/application_service.rb` | `spec/errors/rescue_from_spec.rb` › "declines with what the block returned" |
| `rescue_from` | added by a subclass to the inherited ones | `app/services/citadel/archive_service.rb` | `spec/services/citadel/archive_services_spec.rb` › "adds its own to those of ApplicationService" |
| `rescuable_configs` | reader | `app/services/application_service.rb` | `spec/errors/rescue_from_spec.rb` › "lets a service add its own" |
| `reason.cause` | the rescued exception | `app/services/application_service.rb` | `spec/services/treasury/transfer_gold_spec.rb` › "keeps the exception as the reason's cause" |
| `error!` | `data:` refused; a code whose message needs data raises I18n's error; `message:` | none: caller bugs | `spec/services/proving/services/error_and_rescue_from_spec.rb` › "takes no data:", "raises I18n's error for a code whose message needs data, without message:", "works for such a code with message:" |
| `error!` | never rescued, even by a catch-all `rescue_from` | `app/services/proving/services/herald_house/service.rb` | same › "is not normalized away by a catch-all rescue_from" |
| `rescue_from` | block: no response → raised; block raises; a guard keeps the cause; cannot read the arguments | `app/services/proving/services/herald_house/service.rb` | same › "lets the exception through when the block returns no response", "raises what the block raises", "ends with a guard's decline, given the cause", "cannot read the service's arguments" |
| `rescue_from` | a catch-all does not catch invalid arguments, results, decline data, `initialize`, or a called service's validation error | `app/services/proving/services/herald_house/service.rb` | same › "what rescue_from StandardError does not catch" (six examples, among them "a called service's validation error, raised inside call") |
| `rescue_from` | the last declaration that covers the exception wins; a subclass's over its parent's | none: declaration order | same › "uses the last that covers it within one class too", "lets a subclass's specific declaration win over its parent's broad one" |
| `rescue_from` | `use:` code checked only when an exception is rescued | none | same › "checks the code only when the exception is rescued" |
| `rescue_from` (controller) | a kind's subclass declared later wins; a custom kind's subclass | `app/controllers/proving/http/rescuing_controller.rb` | `spec/requests/proving_http/rescue_from_spec.rb` › "answers a not_found decline with the handler for its kind's subclass", "answers a decline of a kind the app adds…" |

### Guards

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `Servus::Guard` | subclassed, in `app/guards`, autoloaded by Rails | `app/guards/sufficient_gold_guard.rb`, `app/guards/loyal_house_guard.rb`, `app/guards/quorum_guard.rb`, `app/guards/sponsor_can_cover_guard.rb` | `spec/guards/custom_guards_spec.rb` › "lets the service proceed when the vault holds enough" |
| `Servus::Guard` | inside a module, named in full where it is used | `app/guards/ledger/unsealed_vault_guard.rb`, `app/guards/citadel/recorded_sigil_guard.rb` | `spec/services/ledger/seal_vault_spec.rb` › "declines with the full code it gives decline", "declines with citadel.sigil_unrecorded, of the unprocessable kind" |
| `schema arguments:` | the guard's arguments, checked before it is built; a missing one raises `Servus::InvalidArgumentsError` | every guard, e.g. `app/guards/sufficient_gold_guard.rb` | `spec/guards/custom_guards_spec.rb` › "raises Servus::InvalidArgumentsError for a missing argument" |
| `schema arguments:` | more than one argument | `app/guards/quorum_guard.rb`, `app/guards/sponsor_can_cover_guard.rb` | `spec/services/ledger/seal_vault_spec.rb` › "ends the service short of two witnesses" |
| `schema arguments:` | a nil argument raises `Servus::InvalidArgumentsError` | none: passing nil is a caller bug | `spec/guards/custom_guards_spec.rb` › "raises Servus::InvalidArgumentsError when an argument is nil" |
| `schema arguments:` | an argument the schema does not list raises `ArgumentError` | none: it is a caller bug | `spec/guards/custom_guards_spec.rb` › "raises ArgumentError for an argument its schema does not list" |
| `initialize` | handwritten: raises `Servus::InitializerDefinedError` | none: no guard writes one | `spec/errors/exceptions_spec.rb` — "is raised for a guard that defines initialize" |
| `Guard.new` | private: a guard is built by `enforce!` and `passes?` | every guard | `spec/guards/custom_guards_spec.rb` › "keeps new private" |
| `verify` | returns when the guard passes | every guard | `spec/guards/custom_guards_spec.rb` › "passes for a loyal house"; `spec/services/ledger/seal_vault_spec.rb` › "seals the vault" |
| `verify` | calls `decline` when it does not | every guard | `spec/guards/custom_guards_spec.rb` › "declines for a rebellious one", "ends the service when it does not" |
| `verify` | not defined → `NotImplementedError` | none: every guard defines it | `spec/guards/guard_messages_spec.rb` › "raises NotImplementedError when it runs" |
| `decline` | full dotted code + `data:` | `app/guards/sufficient_gold_guard.rb`, `app/guards/sponsor_can_cover_guard.rb` (`treasury.sponsor_cannot_cover`) | `spec/guards/guard_messages_spec.rb` › "is the full code the guard gave decline", "carries the data the guard gave decline" |
| `decline` | full code, written in full inside a namespace | `app/guards/ledger/unsealed_vault_guard.rb` (`ledger.vault_sealed`) | `spec/guards/guard_messages_spec.rb` › "takes its kind from the catalog entry"; `spec/services/ledger/seal_vault_spec.rb` › "declines with the full code it gives decline" |
| `decline` | a code alone, no data | `app/guards/citadel/recorded_sigil_guard.rb` (`citadel.sigil_unrecorded`) | `spec/services/ledger/seal_vault_spec.rb` › "declines with citadel.sigil_unrecorded, of the unprocessable kind" |
| `decline` | top-level code with another kind (`disloyal_house`, `:forbidden`) | `app/guards/loyal_house_guard.rb`, `app/guards/quorum_guard.rb` (`quorum_not_met`) | `spec/guards/custom_guards_spec.rb` › "is forbidden, a kind the catalog gives its code"; `spec/services/ledger/seal_vault_spec.rb` › "ends the service for a house that is not loyal" |
| `decline` | `message:` | none: every guard here takes its message from the catalog | `spec/guards/guard_messages_spec.rb` › "is the one given to decline, when there is one" |
| `decline` | short code refused | none: it is a mistake | `spec/guards/guard_messages_spec.rb` › "raises for a code that is not in the catalog" |
| `decline` | private to the guard | every guard | `spec/guards/custom_guards_spec.rb` › "keeps decline private" |
| `decline` | data checked against the catalog entry's data schema | none: every guard's data fits its entry | `spec/guards/guard_messages_spec.rb` › "has its data checked against the catalog entry's data schema" |
| `Guard.enforce!` | from `call`, ending the service | `app/services/treasury/transfer_gold/service.rb` (`SufficientGoldGuard`), `app/services/ledger/seal_vault/service.rb`, `app/services/treasury/open_vault/service.rb` | `spec/guards/custom_guards_spec.rb` › "ends the service when it does not"; `spec/services/treasury/transfer_gold_spec.rb` › "refuses to move more gold than the vault holds"; `spec/services/treasury/open_vault_spec.rb` › "ends the service for a rebellious house" |
| `Guard.enforce!` | from a private method, ending the service | `app/services/treasury/open_vault/service.rb` (`vouch_for_balance!`, `SponsorCanCoverGuard`) | `spec/services/treasury/open_vault_spec.rb` › "ends the service with the code the guard gives decline"; `spec/guards/custom_guards_spec.rb` › "ends the service, which goes no further" |
| `Guard.enforce!` | several in a row, the first decline ends the service | `app/services/ledger/seal_vault/service.rb` | `spec/services/ledger/seal_vault_spec.rb` › "ends the service short of two witnesses" |
| `Guard.enforce!` | returns nil when the guard passes | every service that enforces one | `spec/guards/custom_guards_spec.rb` › "returns nil when the guard passes", "lets the service carry on when the guard passes" |
| `Guard.enforce!` | outside a service: raises `Servus::Error` of the reason's kind | none in app code: every guard here runs in a service | `spec/guards/custom_guards_spec.rb` › "raises Servus::Error with the guard's reason", "raises the Servus::Error subclass of the reason's kind, with its status" |
| `Guard.passes?` | true / false | `app/services/citadel/assess_standing/service.rb` (`LoyalHouseGuard`, `Citadel::RecordedSigilGuard`, `Ledger::UnsealedVaultGuard`, `SufficientGoldGuard`) | `spec/guards/custom_guards_spec.rb` › "is true when the guard passes, and false when it does not"; `spec/services/citadel/archive_services_spec.rb` › "answers every question for a loyal house with gold", "sees an empty vault with SufficientGoldGuard.passes?" |
| `Guard.passes?` | ends nothing: the service carries on | `app/services/citadel/assess_standing/service.rb` | `spec/guards/custom_guards_spec.rb` › "lets the service carry on either way"; `spec/services/citadel/archive_services_spec.rb` › "sees a neutral house, which LoyalHouseGuard.passes? does not pass", "sees a missing sigil with Citadel::RecordedSigilGuard.passes?", "sees a sealed vault with Ledger::UnsealedVaultGuard.passes?" |
| One guard, two services | enforced by one, checked by another | `app/guards/loyal_house_guard.rb` (`Ledger::SealVault`, `Citadel::AssessStanding`) | `spec/services/ledger/seal_vault_spec.rb` › "ends the service for a house that is not loyal"; `spec/services/citadel/archive_services_spec.rb` › "sees a neutral house, which LoyalHouseGuard.passes? does not pass" |
| A guard's decline | an ordinary decline, no different from the service's own | `app/services/treasury/transfer_gold/service.rb` | `spec/guards/custom_guards_spec.rb` › "is an ordinary decline, the same as one the service returns itself"; `spec/codes/reason_spec.rb` — "is an ordinary reason, with the code and data the guard gave decline" |
| Message | catalog String, no data | `app/guards/citadel/recorded_sigil_guard.rb` | `spec/guards/guard_messages_spec.rb` › "is the catalog entry's, as written, when the guard has no data"; `spec/services/ledger/seal_vault_spec.rb` › "says what the catalog entry says" |
| Message | catalog String with `%{}`, filled from the data | `app/guards/sufficient_gold_guard.rb` | `spec/guards/custom_guards_spec.rb` › "fills the catalog message with the guard's data"; `spec/guards/guard_messages_spec.rb` › "is interpolated from the data when the catalog's has placeholders" |
| Message | I18n `servus.codes.<code>` when the catalog has none | `app/guards/loyal_house_guard.rb`, `config/locales/en.yml` | `spec/guards/custom_guards_spec.rb` › "resolves its message through I18n with interpolation"; `spec/guards/guard_messages_spec.rb` › "is read from servus.codes.<code> in I18n when the catalog has none" |
| Message | no message anywhere → the kind in words | none: every code a guard here declines with has a message | `spec/guards/guard_messages_spec.rb` › "is the kind in words for a code with no message anywhere" |
| Message | translated in a locale file | `app/guards/sponsor_can_cover_guard.rb`, `config/locales/es.yml` | `spec/guards/guard_messages_spec.rb` › "uses the catalog's in the default locale", "uses the locale file's translation when that locale is current"; `spec/services/treasury/open_vault_spec.rb` › "speaks Spanish when asked" |
| Message | data computed in `verify` | `app/guards/quorum_guard.rb` (`witnesses.count`) | `spec/guards/guard_messages_spec.rb` › "is filled from data the guard computes in verify"; `spec/services/ledger/seal_vault_spec.rb` › "fills the catalog message with the data the guard computes" |
| Message | no data → the catalog's, as written | `app/guards/ledger/unsealed_vault_guard.rb` | `spec/guards/guard_messages_spec.rb` › "is the catalog's when the guard gives no data"; `spec/services/ledger/seal_vault_spec.rb` › "takes its message from the catalog" |
| Message | data that does not fill the template raises | none: it is a bug in a guard | `spec/guards/guard_messages_spec.rb` › "raises when the data does not fill the message" |
| `Guard.enforce!` | in a `rescue_from` block, the exception kept as the cause | `app/services/proving/tooling/inspect_vault/service.rb` | `spec/proving/tooling/guards_spec.rb` › "makes the guard's decline the response, with the exception as its cause" |
| `Guard.enforce!` | inside a `stream` block; the SSE `decline` event | `app/services/proving/tooling/count_coins/service.rb`, `app/controllers/proving/tooling/vaults_controller.rb` | same › "leaves the guard's decline on stream.reason", "ends a server-sent event stream with a decline event" |
| `Guard.enforce!` | in a controller, rescued or not (Rails' status) | `app/controllers/proving/tooling/vaults_controller.rb`, `app/controllers/proving/tooling/seals_controller.rb` | same › "is rendered by the controller's rescue_from…", "gets the kind's status from Rails when nothing rescues it" |
| `Guard.enforce!` | leaving a transaction commits it | none: spec-only service | same › "commits what the block wrote before the guard declined" |
| Guard argument | a record or an id, with the guard's own reader | `app/guards/proving/tooling/seal_intact_guard.rb` | same › "takes the id, and finds the record", "keeps the guard's own reader rather than writing one" |
| Guard argument | schema `default` | `app/guards/proving/tooling/purse_weight_guard.rb` | same › "applies a schema default for an argument left out" |
| Guard decline data | checked in a service and a stream, not outside one | `config/servus/codes/proving_tooling.yml` | same › "decline data checked against the catalog entry's data schema" (its examples, among them "is not checked outside a service") |
| Guard | inherited | none: spec-only | same › "inherits the arguments schema, its default and its readers" |

### Preconditions without a guard (`decline` with the treasury codes)

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `treasury.house_rebellious` | `forbidden` (403), data `name`; from a private method | `app/services/treasury/transfer_gold/service.rb` (`refuse_rebellious_house!`), `config/servus/codes/treasury.yml` | `spec/services/treasury/transfer_gold_spec.rb` › "refuses to move gold for a rebellious house", "moves gold for a neutral house"; `spec/requests/treasury_transfers_spec.rb` — "responds with the status of the decline's kind"; `spec/integration/treasury_transfer_spec.rb` › "reports the decline's code, with the status of its kind" |
| `treasury.vault_sealed` | `conflict`, no data; from `call` | `app/services/treasury/transfer_gold/service.rb`, `config/servus/codes/treasury.yml` | `spec/services/treasury/transfer_gold_spec.rb` › "refuses to move gold out of a sealed vault" |
| `treasury.house_attainted` | custom kind `attainted`, data `name`; from `call` | `app/services/treasury/open_vault/service.rb` | `spec/services/treasury/open_vault_spec.rb` › "ends the service for an attainted house" |
| `treasury.vault_exists` | `conflict`, data `name`; from `call` | `app/services/treasury/open_vault/service.rb`, `config/servus/codes/treasury.yml` | `spec/services/treasury/open_vault_spec.rb` › "ends the service for a house that already has a vault, with treasury.vault_exists" |
| `treasury.sponsor_unknown` | `not_found`, no data; from a private method | `app/services/treasury/open_vault/service.rb` (`vouch_for_balance!`), `config/servus/codes/treasury.yml` | `spec/services/treasury/open_vault_spec.rb` › "ends the service for an opening balance with no sponsor, with treasury.sponsor_unknown", "is treasury.sponsor_unknown for a sponsor name no house bears" |
| `treasury.sponsor_without_vault` | `unprocessable`, data `sponsor`; from a private method | `app/services/treasury/open_vault/service.rb` (`vouch_for_balance!`), `config/servus/codes/treasury.yml` | `spec/services/treasury/open_vault_spec.rb` › "ends the service for a sponsor with no vault of its own, with treasury.sponsor_without_vault" |

### Lazy resolvers (`lazily`)

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `finds:` | by id (the default `by:`) | `app/services/ledger/record_entry/service.rb`, `app/services/citadel/archive_service.rb` | `spec/services/ledger/record_entry_spec.rb` › "resolves an id into the record"; `spec/services/lazy_resolvers_spec.rb` › "looks the record up by id" |
| Record passed in | returned without a query | same | `spec/services/ledger/record_entry_spec.rb` › "passes an already-loaded record through without querying"; `spec/services/lazy_resolvers_spec.rb` › "passes a record through" |
| `by:` | another column | `app/services/citadel/summon_maester/service.rb` | `spec/services/citadel/summon_maester_spec.rb` › "finds the record by the named column" |
| Array | ids → `where(id: [...])` | `app/services/citadel/summon_maester/service.rb` | `spec/services/citadel/summon_maester_spec.rb` › "resolves to a relation", "silently omits ids that do not exist, rather than raising" |
| Array + `by:` | names → `where(name: [...])` | `app/services/ledger/seal_vault/service.rb` | `spec/services/lazy_resolvers_spec.rb` › "resolves to the records that match", "is empty when none match" |
| `optional: true` | nil → nil | `app/services/treasury/open_vault/service.rb` | same › "resolves nil to nil" |
| `optional: true` | no match → nil | same | same › "resolves a value that matches nothing to nil" |
| `optional: true` + `by:` | found by name | same | same › "looks the record up by that column"; `spec/services/treasury/open_vault_spec.rb` › "is found by name" |
| Missing record | id → `ActiveRecord::RecordNotFound` → `:record_not_found` | `app/services/application_service.rb` | `spec/services/lazy_resolvers_spec.rb` › "declines as :record_not_found for an id that does not exist" |
| Missing record | `by:` value → `find_by!` raises | `app/services/citadel/summon_maester/service.rb` | `spec/services/citadel/summon_maester_spec.rb` › "reports an unknown key as a :record_not_found decline" |
| Required nil | raises `Lazily::Errors::NotFoundError` | `app/services/ledger/seal_vault/service.rb` (no mapping) | `spec/services/lazy_resolvers_spec.rb` › "raises NotFoundError" |
| Required nil | mapped with `rescue_from` | `app/services/citadel/archive_service.rb` | same › "declines as :record_not_found for nil" |
| Memoization | resolved once per call | `app/services/citadel/assess_standing/service.rb` (reads `house` many times) | same › "queries for the record a single time per call" |
| `lazy_resolvers` | class reader | services above | same › "lists what a service resolves and how", "is empty for a service that resolves nothing" |
| Inheritance | resolver declared in a parent | `app/services/citadel/archive_service.rb` | `spec/services/citadel/archive_services_spec.rb` › "counts a house's ravens" |
| `lazily` | a record of another model → ActiveRecord's `ArgumentError` | none: a caller's bug | `spec/services/proving/services/lazily_spec.rb` › "raises for a record of another model" |
| `lazily` | `by:` a name, required and optional | `app/services/proving/services/claim_throne/service.rb` | same › "finds the record by that column", "resolves a name no house has to nil, rather than failing" |
| `lazily` | optional, `by:`, over an Array | `app/services/proving/services/roll_call/service.rb` | same › "is a relation, even for an optional resolver" |
| `lazily` | a subclass declares a name again with its own options | none | same › "lets a subclass declare a name again, with options of its own" |
| `lazily` | not queried when never read | `app/services/proving/services/muster_host/service.rb` | same › "does not query for a value that is never read" |

### Logging

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| Call line | "Calling X with args: …" | every service call | `spec/logging/service_logging_spec.rb` › "logs the call with its arguments" |
| Completed line | "X completed in Nms (N queries, Nms db)" | every service call | same › "logs the outcome with a duration and the database work" |
| Declined line | "X declined in Nms (N queries, Nms db) with reason: code: message" | `app/services/citadel/consult_records/service.rb` | same › "logs the decline with a duration, as a warning" |
| Declined line | a guard's decline: the same line, with the guard's code and message | `app/services/treasury/transfer_gold/service.rb` (`SufficientGoldGuard`) | same › "logs the decline line, with the guard's code and message" |
| Validation line | "X validation error: …" | `app/services/citadel/consult_records/service.rb` | same › "logs the validation error before raising it" |
| Exception line | "X uncaught exception: Class - message" | `app/services/ledger/seal_vault/service.rb` | same › "logs its class and message before raising it" |
| Stream lines | streamed N values / stream declined | `app/services/ledger/stream_entries/service.rb` | same › "logs how many values were streamed", "logs a stream that declined, and why", "logs nothing for a stream that is never read" |
| Event line | "[id] Event :name (Nms) payload", from the log subscriber | `app/events/raven_requested_event.rb` | same › "logs each event with its timing" |
| Filtering | arguments masked | `config/initializers/servus.rb` | same › "masks a sensitive argument rather than logging it", "does not mask event payloads" |
| Instance `logger` | a service's own lines | `app/services/citadel/assess_standing/service.rb` | same › "go to the same place as the lines Servus writes" |
| `Servus.logger` | defaults to `Rails.logger` | none: the app keeps the default | same › "is Rails.logger unless something else is configured" |
| `config.logger` | replaces it for every service | none: setting it would move every line of the app out of the Rails log | same › "replaces Rails.logger for every service", "receives the lines" |
| `Service.logger=` | per class | none permanently: a logger is a deployment choice; the spec assigns one to `Citadel::ArchiveService` | same › "is used by that class and its subclasses", "receives the lines Servus writes and the service's own" |
| `Service.logger` | inherited by subclasses; others unaffected | `app/services/citadel/archive_service.rb` and its subclasses | same › "is used by that class and its subclasses", "leaves every other service on the default" |
| Log lines | exact text and level of every line; `1 query` / none | `app/services/proving/tooling/inspect_vault/service.rb`, `app/services/proving/tooling/herald/service.rb` | `spec/proving/tooling/log_lines_spec.rb` (all) |
| Log lines | a record argument is logged with `inspect` | `app/services/proving/tooling/inspect_vault/service.rb` | same › "is logged with inspect" |
| Stream line | none when the reader's own code raises | `app/services/proving/tooling/count_coins/service.rb` | same › "writes nothing when the code reading it raises" |
| Finishing line | none for a call left by a `throw` from outside Servus | none: spec-only service | `spec/proving/tooling/notifications_spec.rb` › "with logging on reaches its catch" |

### Config

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `Servus.configure` / `Servus.config` | block yields the config | `config/initializers/servus.rb` | `spec/config/servus_config_spec.rb` › "is what Servus.configure yields" |
| `events_dir` | read by the railtie | none: the app keeps the default (`app/events`) | same › "points the railtie at where events live", "registered every Event class at boot" |
| `services_dir`, `guards_dir`, `tests_dir` | read by the generators | none: the app keeps the default | same › "points the generators at where services, guards and specs go"; "can be pointed elsewhere" |
| `root` | set by the railtie | none in app code: the railtie assigns `Rails.root` | same › "takes relative paths from the application root" |
| `codes_path` | glob under root | `config/initializers/servus.rb` | same › "is read from every file under config/servus/codes", "loaded this app's codes and kinds at boot" |
| Code catalog | a decline that names a kind and not a code is refused | none: a programming mistake | same › "refuses a decline that names a kind instead of a code" |
| `require_service_result_schema` | false | the default, which the app keeps; `app/services/citadel/consult_records/service.rb` relies on it | same › "does not require a result schema" |
| `require_service_result_schema` | true | none: the app keeps it off | same › "refuses a service with no result schema when turned on" |
| `require_event_payload_schema` | true | `config/initializers/servus.rb` | same › "requires a payload schema on every event"; `spec/proving/tooling/config_settings_spec.rb` › "refuses an event with no Event class" |
| `require_event_payload_schema` | false | none: the app keeps it on | `spec/proving/tooling/config_settings_spec.rb` › "emits it unchecked" |
| `default_context` | a lambda reading `Current`, run around actions and around jobs enqueued outside a context, and again as an event is emitted and as a job is made | `config/initializers/servus.rb`, `app/controllers/api_controller.rb`, `app/models/current.rb` | `spec/requests/default_context_spec.rb` › "puts the acting house and the request id in the events' metadata", "has no actor when no house is acting", "gives every call the request id as its correlation id", "runs in the default context, with the job id as its correlation id", "says no `via`, which the lambda says only of a request", "keeps a request's context when the request enqueued it"; `spec/config/servus_config_spec.rb` › "is a lambda the initializer sets" |
| `logging` | on | none: the app keeps the default | same › "is on by default" |
| `logger` | unset → `Rails.logger` | none: the app keeps the default | same › "is unset, so Servus.logger is Rails.logger" |
| `logger` | set | none: see Logging | same › "becomes Servus.logger when set" |
| Lockdown | `.new` private | every service, e.g. `app/services/treasury/transfer_gold/service.rb` | `spec/services/treasury/transfer_gold_spec.rb` › "does not allow direct instantiation"; `spec/config/servus_config_spec.rb` › "keeps .new private on a service with an abstract base" |
| Lockdown | instance `call` private | every service | `spec/config/servus_config_spec.rb` › "makes the instance's call private" |
| `log_filter_parameters` | Rails' list | `config/initializers/servus.rb` | `spec/config/servus_config_spec.rb` › "builds a parameter filter that masks matching keys"; `spec/proving/tooling/config_settings_spec.rb` › "is the list filter_parameter_logging.rb gave Rails" |
| `log_filter_parameters=` | rebuilds `parameter_filter` | none: the app assigns it once | `spec/proving/tooling/config_settings_spec.rb` › "freezes the list it is given, and builds a new filter when it changes" |
| `log_filter_parameters` | empty: nothing filtered | none: the app has a list | `spec/proving/tooling/config_settings_spec.rb` › "masks nothing" |
| `stream_validation` | default `:first` | none: the app keeps the default | `spec/config/servus_config_spec.rb` › "checks the first value of a stream by default" |
| `routers` | list, in order | `config/initializers/servus.rb` | same › "runs the class router before the custom one" |
| `logging` | off: none of the lines; all four notifications still sent | none: the app logs | `spec/proving/tooling/config_settings_spec.rb` › "writes none of Servus's lines", "still sends call.servus, emit.servus, stream.servus and enqueue.servus" |
| `log_filter_parameters` | Regexp, String, Proc, nested, empty; `enqueue.servus`; Rails' list as it stood when `servus.rb` ran | `app/services/proving/tooling/herald/service.rb` | same › "is the list filter_parameter_logging.rb gave Rails" and the other `log_filter_parameters` examples |
| `stream_validation` | `:all`, `:off`; the service's over config; an unknown mode refused | `app/services/proving/tooling/count_coins/service.rb` | same › the `stream_validation` examples |
| `require_service_result_schema` | true: a decline and a stream allowed | `app/services/proving/tooling/herald/service.rb` | same › "lets the decline of a service with no result schema through", "lets a stream service with no result schema complete" |
| `codes_path` | one file, glob, `**`, braces, absolute, no match (empty catalog) | `config/initializers/servus.rb` | same › "gives an empty catalog for a path that matches nothing" and the other `codes_path` examples |


## Events, async, shared schemas and testing helpers

### `emits` (service side)

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `emits` | `on: :complete`, default payload (`result.data`) | `app/services/treasury/transfer_gold/service.rb` (`:gold_transferred_event`) | spec/events/emission_spec.rb — "emits the event whose payload defaults to result.data" |
| `emits` | `on: :decline`, default payload (the reason) | `app/services/ravens/broadcast_decree/service.rb` (`:decree_unheard_event`) | spec/services/ravens/broadcast_decree_spec.rb — "is the reason" |
| `emits` | `on: :decline, with: :method` | `app/services/treasury/transfer_gold/service.rb` (`:transfer_declined_event`) | spec/events/emission_spec.rb — "emits on a guard decline" |
| `emits` | `on: :error!` | `app/services/treasury/transfer_gold/service.rb` (`:transfer_error_event`) | spec/events/emission_spec.rb — "emits before raising" |
| `emits` | several events on one trigger | `app/services/treasury/transfer_gold/service.rb` (three on `:complete`), `app/services/ravens/broadcast_decree/service.rb` (two on `:complete`) | spec/events/emission_spec.rb — "emits every event declared on the trigger, not just the first" |
| `emits` | payload from a block | `app/services/treasury/transfer_gold/service.rb` (`:vault_audited_event`) | spec/events/emission_spec.rb — "builds the second event's payload with its block" |
| `emits` | payload from `with: :method` | `app/services/treasury/transfer_gold/service.rb` (`reason_payload`) | spec/events/emission_spec.rb — "carries the built payload rather than the raw reason" |
| `emits` | `if:` lambda | `app/services/treasury/transfer_gold/service.rb` (`:large_transfer_event`) | spec/events/emission_spec.rb — "skips the event when the condition is not met", "emits it when the condition is met" |
| `emits` | `if:` Symbol | `app/services/ravens/broadcast_decree/service.rb` (`if: :urgent?`) | spec/services/ravens/broadcast_decree_spec.rb — "emits ..., if: with a Symbol" (both ways) |
| `emits` | `unless:` Symbol | `app/services/ravens/broadcast_decree/service.rb` (`unless: :scheduled?`) | spec/services/ravens/broadcast_decree_spec.rb — "emits ..., unless: with a Symbol" (both ways) |
| `emits` | `unless:` lambda | `app/services/ravens/broadcast_decree/service.rb` (`:decree_unheard_event`) | spec/services/ravens/broadcast_decree_spec.rb — "emits ..., unless: with a lambda" (both ways) |
| `emits` | unknown trigger → `ArgumentError` | error path; nothing to write in app code | spec/events/declarations_spec.rb — "rejects an emits trigger other than :complete, :decline and :error!" |
| `emits` | payload checked against the Event's schema | every Event class under app/events | spec/events/emission_spec.rb — "raises when a payload does not match the event's schema" |
| `emits` | no Event class for the name, with `require_event_payload_schema` → `SchemaRequiredError` | `config/initializers/servus.rb` (`require_event_payload_schema = true`) | spec/events/emission_spec.rb — "raises when no Event class is registered for the name" |
| `event_emissions` / `emissions_for` | introspection | introspection; no app-side use by nature | spec/events/emission_spec.rb — "lists what a service declares, grouped by trigger" |
| `emits` | all three triggers on one service; default, block and `with:` payloads; `unless:` Symbol with `with:`; `if:` Symbol on decline | app/services/proving/async/call_banners/service.rb | spec/proving/async/emits_spec.rb — "emits every event declared on :complete, in the order they were declared", "emits nothing for a decline the if: method does not pick", "does not build the payload of an event it skips" |
| `emits` | `on: :error!` emits and enqueues before raising; no `:decline` emit | same | spec/proving/async/emits_spec.rb — "emits before raising, with the block's payload", "enqueues the reaction even though the call raises", "does not also emit on :decline" |
| `emits` | one bad payload stops the rest of the sequence | none by nature (`stub_const`) | spec/proving/async/emits_spec.rb — "has emitted the events before it and none after" |

### Event metadata

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| Metadata | `service` | app/services/ravens/broadcast_decree/service.rb (`emits :decree_broadcast_event`) | spec/services/ravens/broadcast_decree_spec.rb — "names the service that emitted the event" |
| Metadata | actor and attributes from `Servus.with_context` | none by nature outside requests: see `default_context` | spec/services/ravens/broadcast_decree_spec.rb — "carries the actor and attributes set by Servus.with_context" |
| Metadata | one correlation id for the call and its events | every service call | spec/services/ravens/broadcast_decree_spec.rb — "shares one correlation id between the call and the events it emits" |
| Metadata | `Event.emit`: no service | app/jobs/audit_vaults_job.rb | spec/services/ravens/broadcast_decree_spec.rb — "is absent from an Event.emit payload too, which stays as built" |
| Default decline payload | the reason | app/services/ravens/broadcast_decree/service.rb (`emits :decree_unheard_event, on: :decline`) | spec/services/ravens/broadcast_decree_spec.rb — "is the reason" |

### `Servus::Event`

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `event_name` | declared | app/events/vault_audited_event.rb | spec/events/declarations_spec.rb — "uses the name given to event_name" |
| `event_name` | inferred from the class name | every other Event class | spec/events/declarations_spec.rb — "infers a name from the class name, keeping the Event suffix" |
| `event_name` | registers with the bus (`Bus.event_for`) | all Event classes | spec/events/declarations_spec.rb — "registers the class with the bus under that name" |
| `event_name` | second name for one class raises | error path; nothing to write in app code | spec/events/declarations_spec.rb — "refuses a second name for one class" |
| `event_name` | second class for one name raises | error path; nothing to write in app code | spec/events/declarations_spec.rb — "refuses a second class for one name" |
| `schema payload:` | with `$ref` into fragments | app/events/gold_transferred_event.rb and others | spec/matchers/servus_matchers_spec.rb — "checks the payload kind on an event" |
| `enqueue` | mapper block | app/events/gold_transferred_event.rb, large_transfer_event.rb, decree_broadcast_event.rb | spec/events/reactions_spec.rb — "validates the payload and enqueues the reaction" |
| `enqueue` | no block (payload passed through) | app/events/raven_requested_event.rb | spec/events/reactions_spec.rb — "passes the whole payload through as the service's arguments" |
| `enqueue` | no block, given a completed call's data (the default `on: :complete` payload) | app/events/proving/async/raven_readied_event.rb | spec/proving/async/data_passed_through_spec.rb — "enqueues the reaction with the call's data as its arguments" |
| `enqueue` | several on one event | app/events/gold_transferred_event.rb | spec/events/declarations_spec.rb — "lists every declaration, with its options" |
| `enqueue` | `queue:` | app/events/gold_transferred_event.rb | spec/events/reactions_spec.rb — "routes the reaction to its declared queue" |
| `enqueue` | `wait:` | app/events/gold_transferred_event.rb | spec/events/reactions_spec.rb — "applies the declared delay" |
| `enqueue` | `priority:` | app/events/gold_transferred_event.rb | spec/events/declarations_spec.rb — "passes priority: to the job" |
| `enqueue` | `queue:` and `priority:` together | app/events/urgent_decree_event.rb | spec/events/declarations_spec.rb — "passes queue: and priority: to the job" |
| `enqueue` | `wait_until:` | not on an Event class: the value is read at class load, so the app schedules from app/routers/decree_digest_router.rb instead (see section 4) | spec/events/declarations_spec.rb — "passes wait_until: to the job" |
| `enqueue` | `if:` | app/events/gold_transferred_event.rb | spec/events/declarations_spec.rb — "leaves out a reaction whose condition is not met" |
| `enqueue` | `unless:` | app/events/decree_broadcast_event.rb | spec/events/declarations_spec.rb — "enqueue ..., unless:" (both ways) |
| `enqueue` | unknown option (e.g. `async:`) → `ArgumentError` | error path; nothing to write in app code | spec/events/declarations_spec.rb — "rejects an enqueue option it does not know" |
| `Event.emit` | from a job | app/jobs/audit_vaults_job.rb | spec/events/declarations_spec.rb — "emits one event per vault" |
| `Event.emit` | from a rake task | lib/tasks/ravens.rake (`ravens:request`) | spec/events/declarations_spec.rb — "emits the event, which enqueues its reaction" |
| `Event.emit` | validates the payload | app/jobs/audit_vaults_job.rb | spec/events/reactions_spec.rb — "rejects a payload that does not match the event's schema" |
| `Event.emit` | no name configured raises | error path; nothing to write in app code | spec/events/declarations_spec.rb — "cannot emit before it has a name" |
| `Event.handle` | enqueue without the bus | testing aid; no app-side use by nature | spec/events/reactions_spec.rb — "enqueues the reactions without going through the bus" |
| `Event.invocations` | list of declarations | introspection; no app-side use by nature | spec/events/declarations_spec.rb — "lists every declaration, with its options", "is empty for an event that declares none" |
| `Event.invocations_for` | invocations a payload would produce | used by the gem's ClassRouter (`config/initializers/servus.rb`, `routers`) | spec/events/declarations_spec.rb — "builds the invocations a payload would produce" |
| `event_name` | inferred for a namespaced class, namespace dropped | app/events/proving/async/host_assembled_event.rb | spec/proving/async/event_classes_spec.rb — "infers a name from a namespaced class without its namespace" |
| `Event.emit` | `InvalidEventError` before any reaction | app/events/proving/async/banners_called_event.rb | spec/proving/async/event_classes_spec.rb — "raises InvalidEventError for a payload that breaks the schema, before any reaction" |
| `enqueue` | `wait_until:` a fixed time; `if:` with `unless:`; `queue:` / `priority:` over `async` defaults; a record via GlobalID | app/events/proving/async/banners_called_event.rb | spec/proving/async/event_classes_spec.rb — "schedules a reaction for a fixed time with wait_until:", "leaves out a reaction whose unless: is met, even when its if: is too", "routes a reaction with queue: and priority:, which win over the service's async defaults", "carries a record to the job as a GlobalID" |
| `enqueue` | reactions run (`perform_enqueued_jobs`, JSON, inline; a delayed reaction under inline raises) | same | spec/proving/async/event_classes_spec.rb — "running the reactions", "running the reactions inline" |
| `require_event_payload_schema` | off: an unregistered name and a schema-less class emitted; on: both refused | app/events/proving/async/rumour_spread_event.rb | spec/proving/async/event_payload_schema_spec.rb (all) |

### Bus, routers, invocations

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `Bus.emit` | private: events reach the bus through `emits` and `Event.emit` | `emits` (`app/services/treasury/transfer_gold/service.rb`) and `Event.emit` (app/jobs/audit_vaults_job.rb) | spec/events/reactions_spec.rb — "contributes a reaction the Event class does not declare" |
| `Bus.subscribe_all` | block with name, payload, metadata | no app use by nature: for audit logs and metrics | spec/events/reactions_spec.rb — "observes every event that crosses the bus, with its metadata" |
| `Bus.subscribe_all` | a subscriber that raises is logged and reported, not raised | same | spec/events/reactions_spec.rb — "keeps a broken subscriber from reaching the code that emitted" |
| `config.routers` | ClassRouter plus custom routers | `config/initializers/servus.rb` (`to_prepare`) | spec/config/servus_config_spec.rb — "runs the class router before the custom one" |
| `Servus::Events::Router` | custom subclass, `resolve` | app/routers/raven_roster_router.rb, app/routers/decree_digest_router.rb | spec/events/reactions_spec.rb — "contributes a reaction the Event class does not declare"; spec/events/declarations_spec.rb — "contribute nothing for an event they do not know" |
| `Servus::Events::Router` | base `resolve` → `NotImplementedError` | error path; nothing to write in app code | spec/events/declarations_spec.rb — "must implement resolve" |
| `Invocation` | `options: { queue: }` | app/routers/raven_roster_router.rb | spec/events/reactions_spec.rb — "contributes a reaction the Event class does not declare" |
| `Invocation` | `options: { wait_until:, priority: }` | app/routers/decree_digest_router.rb | spec/events/declarations_spec.rb — "can schedule a reaction with wait_until: and priority:" |
| `Invocation#key` | ignores options, differs by params | used by the bus | spec/events/reactions_spec.rb — "ignores scheduling options when comparing", "distinguishes different params" |
| Bus de-duplication | two routers, same invocation → one job | `config/initializers/servus.rb` (`routers`) | spec/events/declarations_spec.rb — "are de-duplicated when two resolve the same invocation" |
| `Invocation#enqueue` | service without `call_async` → `AsyncBackendMissingError` | error path; nothing to write in app code | spec/events/declarations_spec.rb — "cannot enqueue a service that has no call_async" |
| `config.routers` | a custom router first or second; ClassRouter alone; custom alone; none; a router raising; `Invocation` refuses `if:` and drops nil options | app/routers/proving/async/muster_router.rb | spec/proving/async/routers_spec.rb (all) |
| `Bus.subscribe_all` | other subscribers still run; logged; reported to `Rails.error`; heard after the reactions are enqueued; unsubscribe | none by nature | spec/proving/async/subscribe_all_spec.rb (all) |
| Event emitted outside any context | its own correlation id, carried to its reactions; the event is their calls' cause | app/events/proving/async/banners_called_event.rb | spec/proving/async/causation_tree_spec.rb — "gives the event a correlation id and no cause", "enqueues the reaction with the event as its cause and the event's correlation id", "makes the event the cause of its reaction's call", "keeps the event's correlation id in its reaction's call" |

### Async

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `call_async` | no options | lib/tasks/ravens.rake (`ravens:decree`) | spec/async/scheduling_and_errors_spec.rb — "enqueues the service's job with the task's arguments" |
| `call_async` | from inside a service | `app/services/ravens/broadcast_decree/service.rb` (`send_raven_to`) | spec/services/ravens/broadcast_decree_spec.rb — "passes the service's own arguments to each job", "sends a raven to each house when the jobs run" |
| `set(...).call_async` | `queue:` | `app/services/ravens/broadcast_decree/service.rb` (urgent) | spec/services/ravens/broadcast_decree_spec.rb — "sends an urgent decree at once with queue: and priority:"; spec/async/call_async_spec.rb — "lets a queue given to set override the declared one" |
| `set(...).call_async` | `priority:` | `app/services/ravens/broadcast_decree/service.rb` (urgent) | spec/async/scheduling_and_errors_spec.rb — "sets a priority with priority:" |
| `set(...).call_async` | `wait:` | `app/services/ravens/broadcast_decree/service.rb` (routine) | spec/async/call_async_spec.rb — "accepts a delay"; spec/services/ravens/broadcast_decree_spec.rb — "delays a routine decree with wait: and sets its priority with priority:" |
| `set(...).call_async` | `wait_until:` | `app/services/ravens/broadcast_decree/service.rb` (`deliver_at`) | spec/services/ravens/broadcast_decree_spec.rb — "holds a decree for a given time with wait_until:"; spec/async/scheduling_and_errors_spec.rb — "schedules for a time with wait_until:" |
| `set(...).call_async` | several options at once; an unknown one → `ArgumentError` | `app/services/ravens/broadcast_decree/service.rb` (routine) | spec/async/scheduling_and_errors_spec.rb — "takes several options in one set", "refuses an option ActiveJob does not schedule by" |
| `call_async` | every keyword is a service argument, `queue:` included | `app/services/ravens/broadcast_decree/service.rb` | spec/async/scheduling_and_errors_spec.rb — "keeps every scheduling option out of the service's arguments"; spec/async/call_async_spec.rb — "passes an argument named like a scheduling option to the service", "runs the service with that argument" |
| `async` | block: `queue_as`, `queue_with_priority` | `app/services/treasury/transfer_gold/service.rb`, `app/services/ravens/dispatch_message/service.rb`, app/services/ravens/courier_service.rb | spec/async/call_async_spec.rb — "applies the declared queue and priority" |
| `async` | block: `retry_on`, `discard_on` | `app/services/treasury/transfer_gold/service.rb` | spec/async/call_async_spec.rb — "applies the block form's retry policy" |
| Generated job | sibling constant, `servus_service` | every service | spec/async/call_async_spec.rb — "is a sibling constant named after the service", "knows which service it runs" |
| Generated job | named after a class not called `Service` | app/services/ravens/courier_service.rb | spec/async/scheduling_and_errors_spec.rb — "is named after the base service" |
| Generated job | inherits from the parent service's job | `app/services/ravens/broadcast_decree/service.rb` < Ravens::CourierService | spec/async/scheduling_and_errors_spec.rb — "is the superclass of each subclass's job", "is not an ancestor of a job outside its family" |
| `async` | settings inherited by subclasses | app/services/ravens/courier_service.rb → `app/services/ravens/broadcast_decree/service.rb` | spec/async/scheduling_and_errors_spec.rb — "hands its queue and priority down"; spec/services/ravens/broadcast_decree_spec.rb — "inherits the queue and priority the base declares with `async`" |
| Job run | full lifecycle, validation inside the job | `app/services/ravens/dispatch_message/service.rb` and others via jobs | spec/async/call_async_spec.rb — "runs the full service lifecycle", "still validates arguments inside the job" |
| Error | anonymous service → `AnonymousServiceError` | error path; nothing to write in app code | spec/async/call_async_spec.rb — "cannot be generated for an anonymous service" |
| Error | `JobNameConflictError` (app already defines the job constant) | error path; nothing to write in app code | spec/async/scheduling_and_errors_spec.rb — "a job name the application already uses" (three examples) |
| Error | `JobEnqueueError` wraps an enqueueing error | error path; nothing to write in app code | spec/async/scheduling_and_errors_spec.rb — "raises JobEnqueueError" |
| Error | `AsyncError` parent class | error path; nothing to write in app code | spec/async/scheduling_and_errors_spec.rb — "shares a parent class with the other async errors" |
| Error | `Servus::Error` and validation errors pass through unwrapped | `app/services/ravens/dispatch_message/service.rb` (`error!`) | spec/async/scheduling_and_errors_spec.rb — "re-raises a Servus::Error from error!", "re-raises a validation error" |
| `enqueue.servus` notification | payload with service, args, job | no app subscriber (other area) | spec/instrumentation/notifications_spec.rb — describe "enqueue.servus" |
| `call_async` | a record argument via GlobalID (`:test`, JSON, inline); a deleted or unsaved record; a Proc refused as `JobEnqueueError`; a `queue` argument beside `set(queue:)` | app/services/proving/async/herald/service.rb, app/services/proving/async/send_raven/service.rb | spec/proving/async/call_async_spec.rb (all) |
| `call_async` | arguments checked when the job runs, not at enqueue | app/services/proving/async/send_raven/service.rb | spec/proving/async/call_async_spec.rb — "enqueues a job whose arguments break the schema", "raises InvalidArgumentsError when that job runs" |
| `call_async` | under `:inline`, the service's own exception reaches the caller as itself | none: spec-only service | spec/proving/async/call_async_spec.rb — "lets an exception the service raised through as it is", "lets Servus's own errors through as they are" |
| `async` block | `retry_on` fails then succeeds; runs out of attempts; `discard_on`; a decline response not retried; inline | app/services/proving/async/cross_narrow_sea/service.rb | spec/proving/async/job_retries_spec.rb (all) |
| Generated job | conflict with a real `app/jobs` class; reload; `install!` skips the stale class; alias; rename | app/services/proving/async/relieve_watch.rb, app/jobs/proving/async/relieve_watch_job.rb | spec/proving/async/job_classes_spec.rb (all) |
| Context in jobs | carried (`:test`, JSON, inline); Symbols and Times survive JSON; `default_context` nil, returning nil, naming an id, raising; request → job; threads | app/controllers/proving/async/musters_controller.rb | spec/proving/async/context_in_jobs_spec.rb — "brings a Symbol back as a Symbol from JSON", "brings a Time back as a Time from JSON", "shows the running call's own id as Servus.context.causation_id inside the job's service" and the rest of the file |
| Context in jobs | the job call's correlation and cause | app/services/proving/tooling/herald/service.rb | spec/proving/tooling/notifications_spec.rb — "carries the context to the job's call" |
| Causation tree | service → event → job → service → event → job, rebuilt from ids; from a request | app/controllers/proving/async/musters_controller.rb | spec/proving/async/causation_tree_spec.rb — "rebuilds the whole tree from the causation ids", "rebuilds the same tree, correlated by the request id, after the jobs run" |

### Shared schemas

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `Schema.register` | fragment under a key | `config/initializers/servus.rb` (`core`, `houses` from config/schemas/westeros.rb) | spec/schemas/registry_spec.rb — "lists what the initializer registered", "accepts a fragment and makes it referenceable" |
| `Schema.register` | stores a frozen copy | `config/initializers/servus.rb` | spec/schemas/registry_spec.rb — "deep-freezes what it stores ...", "copies the input ..." |
| `Schema.register` | same value again is a no-op | `config/initializers/servus.rb` (`to_prepare` runs on each reload) | spec/schemas/registry_spec.rb — "treats an identical re-registration as a no-op"; spec/schemas/declaration_spec.rb — "does not, when the fragment is the same as before" |
| `Schema.register` | different value replaces and invalidates | `config/initializers/servus.rb` (a reload after editing a fragment) | spec/schemas/registry_spec.rb — "replaces and invalidates when the value differs"; spec/schemas/declaration_spec.rb — "recompiles the schemas that refer to it", "validates against the new fragment from then on" |
| `Schema.register` | key with `/` → `InvalidKeyError` | error path; nothing to write in app code | spec/schemas/registry_spec.rb — "rejects a key containing the ref path separator" |
| `Schema.register` | blank key → `InvalidKeyError` | error path; nothing to write in app code | spec/schemas/declaration_spec.rb — "rejects a blank key" |
| `Schema.register` | non-Hash → `ArgumentError` | error path; nothing to write in app code | spec/schemas/registry_spec.rb — "rejects a fragment that is not a Hash" |
| `$ref` | raw `{ "$ref" => "#/key/path" }`; there is no ref builder | `app/services/ravens/broadcast_decree/service.rb`, `app/services/ravens/dispatch_message/service.rb`, `app/services/treasury/transfer_gold/service.rb`, app/events/*.rb, app/services/ravens/courier_service.rb | spec/schemas/registry_spec.rb — "is a raw $ref hash; there is no ref builder" |
| `$ref` literal | cross-fragment and within a fragment | config/schemas/westeros.rb (`houses.summary`), app/services/ledger/record_entry/service.rb | spec/schemas/registry_spec.rb — "follows refs across fragments and within them" |
| `$ref` | sibling keys override the target | compile-time behaviour; no app-side use | spec/schemas/registry_spec.rb — "lets sibling keys override the fragment" |
| `$ref` | target's `$schema` / `$id` dropped | compile-time behaviour; no app-side use | spec/schemas/declaration_spec.rb — "drops a fragment's document metadata where it is referenced" |
| `Schema.keys` | list | lib/schema_catalog.rb (through `compile_all`) | spec/schemas/registry_spec.rb — "lists what the initializer registered" |
| `Schema.fetch` | whole fragment, by path, refs intact | introspection; no app-side use by nature | spec/schemas/registry_spec.rb — "fetches a whole fragment", "fetches a definition by path", "returns fragments as authored, refs intact" |
| `Schema.resolve` | refs resolved | introspection; no app-side use by nature | spec/schemas/registry_spec.rb — "resolves refs when asked to" |
| `Schema.compile_all` | every fragment compiled | lib/schema_catalog.rb, lib/tasks/schemas.rake | spec/schemas/declaration_spec.rb — "holds every fragment, compiled", "is what `rake schemas:export` prints" |
| `Schema.compile` | ad-hoc schema | used by the gem for every declared schema | spec/schemas/registry_spec.rb — "resolves refs in a schema that is not attached to any class" |
| `Schema.compile` | `nil` → `nil` | compile-time behaviour; no app-side use | spec/schemas/declaration_spec.rb — "returns nil for no schema" |
| `Schema.compile` | `context:` in the error message | used by the gem for declared schemas | spec/schemas/declaration_spec.rb — "says which schema it was compiling" |
| `Schema.generation` | changes when the registry changes | used by the gem to recompile | spec/schemas/declaration_spec.rb — "moves the registry to a new generation" |
| `Schema.cache` | `size`, `generation`, `invalidate!` | used by the gem | spec/schemas/declaration_spec.rb — "the resolution cache" (two examples) |
| `Schema.snapshot` / `restore` | isolate a spec | spec/support/schema_registry.rb | spec/schemas/declaration_spec.rb — "puts the registry back as it was" |
| `Schema.reset!` | empty the registry | testing aid; no app-side use by nature | spec/schemas/declaration_spec.rb — "empties the registry" |
| Error | `UnknownKeyError` with a suggestion | error path; nothing to write in app code | spec/schemas/registry_spec.rb — "raises for an unregistered key and suggests the nearest one" |
| Error | `UnknownKeyError`, nothing registered | error path; nothing to write in app code | spec/schemas/declaration_spec.rb — "names the cause when nothing is registered at all" |
| Error | `RefNotFoundError`, missing path | error path; nothing to write in app code | spec/schemas/registry_spec.rb — "raises for a path that is not there, listing what is" |
| Error | `RefNotFoundError`, path runs into a non-Hash | error path; nothing to write in app code | spec/schemas/declaration_spec.rb — "rejects a path that runs into a value which is not a Hash" |
| Error | `InvalidRefError`: local, remote | error path; nothing to write in app code | spec/schemas/registry_spec.rb — "rejects a local ref by name ...", "rejects a remote ref" |
| Error | `InvalidRefError`: not a String, `#/` | error path; nothing to write in app code | spec/schemas/declaration_spec.rb — "rejects a $ref that is not a String", "rejects a $ref that names no fragment" |
| Error | `CircularReferenceError` | error path; nothing to write in app code | spec/schemas/registry_spec.rb — "detects a cycle and names every hop" |
| Error | `DepthExceededError` | error path; nothing to write in app code | spec/schemas/declaration_spec.rb — "stops at a schema nested deeper than it will follow" |
| Error | `Servus::Schema::Error` parent | error path; nothing to write in app code | spec/schemas/declaration_spec.rb — "has one parent class for all of them" |
| Fragment | `core.$defs.gold_dragons`, `record_id` | `app/services/treasury/transfer_gold/service.rb`, app/services/ledger/record_entry/service.rb, events | spec/schemas/registry_spec.rb — "fetches a definition by path" |
| Fragment | `core.$defs.timestamp` | `app/services/ravens/broadcast_decree/service.rb` (`deliver_at`) | spec/services/ravens/broadcast_decree_spec.rb — "holds a decree for a given time with wait_until:" |
| Fragment | `houses.$defs.summary`, `standing` | app/services/ravens/courier_service.rb, app/services/ledger/record_entry/service.rb | spec/services/ravens/broadcast_decree_spec.rb — "validates its result against the inherited schema" |

### Schema declaration on a class

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `Service.schema_for` | compiled schema by kind (Symbol or String) | lib/schema_catalog.rb | spec/schemas/declaration_spec.rb — "returns a compiled schema, refs resolved, for a kind", "accepts the kind as a String" |
| `Service.schema_for` | undeclared kind → nil | lib/schema_catalog.rb (`compact`) | spec/schemas/declaration_spec.rb — "returns nil for a kind the service does not declare" |
| `Service.schema_for` | unknown kind → `ArgumentError` | error path; nothing to write in app code | spec/schemas/declaration_spec.rb — "raises for a kind that does not exist" |
| `Service.schema_types` | service kinds, event kind | lib/schema_catalog.rb | spec/schemas/declaration_spec.rb — "lists the kinds a service can declare, and the one an event can" |
| `schema` | nil value → `ArgumentError` | error path; nothing to write in app code | spec/schemas/declaration_spec.rb — "rejects a nil schema" |
| `schema` | unknown kind → `ArgumentError` | error path; nothing to write in app code | spec/schemas/declaration_spec.rb — "rejects a kind the class does not have" |
| Inheritance | base class's schema used by a subclass | app/services/ravens/courier_service.rb → `app/services/ravens/broadcast_decree/service.rb` | spec/schemas/declaration_spec.rb — "uses the base class's schema for a kind the subclass does not declare"; spec/services/ravens/broadcast_decree_spec.rb — "uses the base class's result schema beside its own arguments schema", "validates its result against the inherited schema" |
| Inheritance | subclass adds its own kind | `app/services/ravens/broadcast_decree/service.rb` (`arguments`) | spec/schemas/declaration_spec.rb — "keeps its own schema for the kind it declares" |
| Inheritance | subclass replaces a kind | not needed by the app; behaviour of the gem | spec/schemas/declaration_spec.rb — "replaces the base class's schema when it declares the same kind" |
| Recompilation | after a fragment is registered again | `config/initializers/servus.rb` (`to_prepare`) | spec/schemas/declaration_spec.rb — "recompiles the schemas that refer to it" |

### Testing helpers

There is no app-side use of a test helper by nature; "Used in" names the spec support or the app code the helper is pointed at.

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `be_completed` | completed / declined | none by nature (matcher) | spec/matchers/servus_matchers_spec.rb — "passes for a completed Response", "fails for a declined Response" |
| `be_completed` | not a Response | none by nature (matcher) | spec/matchers/servus_matchers_spec.rb — "fails for anything that is not a Response" |
| `be_declined` | any, full code, group, `kind:`; last segment refused | none by nature (matcher) | spec/matchers/servus_matchers_spec.rb — the `be_declined` examples |
| `be_declined` | `.with_message`, `.with_data` | none by nature (matcher) | spec/matchers/servus_matchers_spec.rb — "chains an exact message", "chains the decline's data" |
| `be_declined` | a guard's decline, by its code | none by nature (matcher) | spec/matchers/servus_matchers_spec.rb — "matches it by the code the guard gave decline", "chains an exact message and data" |
| `be_declined` | not a Response | none by nature (matcher) | spec/matchers/servus_matchers_spec.rb — "fails and says what it was given" |
| `raise_service_error` | any, code, group, `kind:`, negated | none by nature (matcher) | spec/requests/citadel_houses_spec.rb — the "declines, as exceptions" examples; spec/async/scheduling_and_errors_spec.rb — "re-raises a Servus::Error from error!" |
| `have_schema` | each kind, payload, undeclared | none by nature (matcher) | spec/matchers/servus_matchers_spec.rb — the `have_schema` examples |
| `have_schema` | inherited schema | none by nature (matcher) | spec/matchers/servus_matchers_spec.rb — "passes for an inherited schema" |
| `have_schema` | negated message | none by nature (matcher) | spec/matchers/servus_matchers_spec.rb — "says which class and kind, when negated and the schema is there" |
| `have_schema` | broken ref raises | none by nature (matcher) | spec/matchers/servus_matchers_spec.rb — "surfaces a broken ref rather than passing" |
| `emit_event` | Symbol, Event class, `.with`, negated | none by nature (matcher) | spec/matchers/servus_matchers_spec.rb — the `emit_event` examples |
| `call_service` | called, `.with`, `.async`, sync | none by nature (matcher) | spec/matchers/servus_matchers_spec.rb — the `call_service` examples; spec/events/reactions_spec.rb — "is visible to the call_service matcher with .async" |
| `servus_completed_response` | data | none by nature (builder) | spec/matchers/servus_matchers_spec.rb — "builds a completed Response with the data given" |
| `servus_declined_response` | code + `data:`: kind and message from the entry | none by nature (builder) | spec/matchers/servus_matchers_spec.rb — "builds a declined Response from a catalog code"; spec/services/iron_bank/loans/request_spec.rb — "is what servus_declined_response builds for a stub" |
| `servus_declined_response` | `message:` | none by nature (builder) | spec/matchers/servus_matchers_spec.rb — "takes a message of its own over the catalog's" |
| `servus_declined_response` | a kind or short code refused | none by nature (builder) | spec/matchers/servus_matchers_spec.rb — "refuses a name that is not a catalog code" |
| `sse_events` | parses an SSE body | none by nature (helper) | spec/requests/ledger_entries_spec.rb — "sends an event per value", "sends unnamed events" |
| Support | `:inline_jobs` tag | spec/support/active_job.rb | spec/async/call_async_spec.rb — "running the job" |
| Support | `:schema_registry` tag | spec/support/schema_registry.rb | spec/schemas/declaration_spec.rb — "registering a fragment again" |
| Support | `run_task` | spec/support/rake_tasks.rb | spec/async/scheduling_and_errors_spec.rb — "enqueues the service's job with the task's arguments" |
| `emit_event` | `.with_metadata`, with `.with`, attributes nested, failure message | none by nature (matcher) | spec/proving/async/emits_spec.rb — "emit_event(...).with_metadata" (five examples) |
| Test matchers | failure messages, `.async.with`, negated, builders, used as an app spec would | none by nature (matcher) | spec/proving/tooling/testing_helpers_spec.rb (all) |
| `Servus::Testing::Minitest` | `assert_completed`, `assert_declined`, `assert_emits_event`, `refute_emits_event`, `assert_service_called`, `refute_service_called`, `assert_service_error`, `assert_schema` | none by nature (assertions) | spec/matchers/minitest_assertions_spec.rb (all) |
| `call_service` | without `.async`: the service runs and the caller gets its response | none by nature (matcher) | spec/proving/tooling/testing_helpers_spec.rb — "sees a synchronous nested call when the caller does not read the result"; "sees the Herald call InspectVault" |
| `raise_service_error` | refuses `.and`, as `raise_error` does | none by nature (matcher) | spec/proving/tooling/testing_helpers_spec.rb — "refuses a compound expectation, as raise_error does" |
| `sse_events` | String events and multi-line `data:` | none by nature (helper) | spec/requests/proving_http/streaming_spec.rb — "can be read back with sse_events" |


## Reasons, errors, controllers, streaming, notifications and generators

### Servus::Reason

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `Reason#code` | the full code the service wrote | `app/services/treasury/transfer_gold/service.rb` (`decline(:"treasury.house_attainted")`) | `spec/codes/reason_spec.rb` — "has the full code the service wrote" |
| `Reason#kind` | from the catalog entry | `app/controllers/citadel/records_controller.rb` (`status_of(reason)`) | `spec/codes/reason_spec.rb` — "has the kind of its catalog entry" |
| `Reason#message` | read from the reason | `app/controllers/iron_bank/loans_controller.rb` (`reason.message`) | `spec/codes/reason_spec.rb` — "has a message, filled from its data" |
| `Reason#data` | method and key access | `app/services/treasury/transfer_gold/service.rb` (`data: { name: }`), rendered through `reason.to_h` | `spec/codes/reason_spec.rb` — "has its data" |
| `Reason#entry` | entry of a catalogued code (`code`, `kind`, `source`) | No app use by nature: introspection for tooling, the app renders `to_h` | `spec/codes/reason_spec.rb` — "has the catalog entry it was made from" |
| `Reason#entry` | present for a code with no message | `config/servus/codes/iron_bank.yml` (`frozen`) | `spec/codes/reason_spec.rb` — "has its code, its kind and its entry" |
| `Reason#cause` | nil without an exception | `app/services/application_service.rb` (header) | `spec/codes/reason_spec.rb` — "has no cause" |
| `Reason#cause` | the rescued exception | `app/services/application_service.rb` (`rescue_from`) | `spec/codes/reason_spec.rb` — "keeps the exception as its cause" |
| `Servus::Reason` | a guard's: the same class, with the guard's code and data | `app/services/treasury/transfer_gold/service.rb` (`SufficientGoldGuard`) | `spec/codes/reason_spec.rb` — "is an ordinary reason, with the code and data the guard gave decline" |
| `Reason#matches?` | full code | `app/controllers/treasury/transfers_controller.rb` (`on.decline(:"treasury.insufficient_gold")`) | `spec/codes/reason_spec.rb` — "matches its full code" |
| `Reason#matches?` | code without its groups raises | No app use by nature (it is a mistake) | `spec/codes/reason_spec.rb` — "raises for its code without the groups" |
| `Reason#matches?` | group | `app/controllers/treasury/transfers_controller.rb` (`on.decline(:treasury)`) | `spec/codes/reason_spec.rb` — "matches a group it is in"; "raises for part of a group's name" |
| `Reason#matches?` | `kind:` | `app/controllers/citadel/records_controller.rb` (`on.decline(kind: :not_found)`) | `spec/codes/reason_spec.rb` — "matches its kind, given as kind:" |
| `Reason#matches?` | a kind in a code's place, or an unknown kind, raises | No app use by nature (it is a mistake) | `spec/codes/reason_spec.rb` — "raises for a kind in a code's place, and says to use kind:"; "raises for a kind nobody declared" |
| `Reason#matches?` | String name; no match | `app/controllers/**` (via `on.decline`) | `spec/codes/reason_spec.rb` — "takes a String as readily as a Symbol"; "matches nothing else" |
| `Reason#to_h` | `{code:, kind:, message:, data:}` | `app/controllers/api_controller.rb` | `spec/codes/reason_spec.rb` — "is its code, kind, message and data" |
| `Reason#as_json` | same shape through `render json:` | `app/controllers/api_controller.rb` | `spec/codes/reason_spec.rb` — "serializes to JSON the same way" |
| `Reason#to_s` | `code: message` | Log line and `Servus::Error#message` (no explicit app call by nature) | `spec/codes/reason_spec.rb` — "prints as its code and message" |
| `Reason#inspect` | class, code, kind, message | No app use by nature: console and test output | `spec/codes/reason_spec.rb` — "inspects as its class, code, kind and message" |
| `Reason#message` | no message anywhere: the kind in words | `config/servus/codes/iron_bank.yml` (`frozen`) | `spec/codes/reason_spec.rb` — "reads as the kind in words when it is given no message" |
| Kind-only decline | refused: a decline names a code | No app use by nature | `spec/codes/reason_spec.rb` — "cannot be built" |

### The catalog files

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `config.codes_path` | a glob over several files | `config/initializers/servus.rb`, `config/servus/codes/*.yml` | `spec/codes/catalog_spec.rb` — "are every match of the glob in config.codes_path" |
| `config.root` | set by the railtie | `config/initializers/servus.rb` (relative path) | `spec/codes/catalog_spec.rb` — "are found from config.root" |
| `Servus::Codes.files` | list of files read | `config/initializers/servus.rb` (comment); no call by nature, it is introspection | `spec/codes/catalog_spec.rb` — "are every match of the glob in config.codes_path" |
| `Servus::Codes.catalog` / `#codes` | one catalog, of the app's files only | `app/controllers/citadel/records_controller.rb` (`Servus::Codes.catalog`) | `spec/codes/catalog_spec.rb` — "are read into one catalog, the codes the app's guards use among them" |
| `Catalog#[]`, `Entry#source` | entry by full code, its file | No app use by nature: introspection | `spec/codes/catalog_spec.rb` — "remember which file each entry came from" |
| Railtie: watchable files | catalog reloaded in development | `config/servus/codes/*.yml` (the files watched) | `spec/codes/catalog_spec.rb` — "are watched by Rails for changes" |
| `Servus::Codes.reload!` | reads the files as they are now | No app call by nature: the railtie calls it on reload | `spec/codes/catalog_spec.rb` — "picks up what the files say now" |
| `Servus::Codes.reload!` | no file matches: an empty catalog | No app use by nature (a misconfiguration) | `spec/codes/catalog_spec.rb` — "is empty when no file matches" |
| `Servus::Codes.catalog=` | restore a catalog | No app use by nature: test seam | `spec/codes/catalog_spec.rb` — "keeps the last good catalog when a reload fails" (restored in `around`) |
| Entry key `kind` | required | every entry in `config/servus/codes/*.yml` | `spec/codes/reason_spec.rb` — "has the kind of its catalog entry" |
| Entry key `message` | a String with `%{}` | `config/servus/codes/treasury.yml` | `spec/requests/treasury_transfers_spec.rb` — "interpolates the decline's data into the message" |
| Entry key `message` | one String; translations in locale files, a Hash of locales refused | `config/servus/codes/citadel.yml`, `config/locales/es.yml` | `spec/requests/citadel_records_spec.rb` — "speaks the reader's language"; `spec/codes/message_spec.rb` — "is refused in the catalog as a Hash of locales" |
| Entry key `message` | absent | `config/servus/codes/iron_bank.yml` (`declined`, `frozen`) | `spec/services/iron_bank/loans/request_spec.rb` — "is the kind in words when there is no message at all" |
| Entry key `description` | never shown | `config/servus/codes/iron_bank.yml` | `spec/services/iron_bank/loans/request_spec.rb` — "is never the entry's description"; `spec/codes/message_spec.rb` — "is on the entry, and is not the message" |
| Entry key `data` | schema checked at the decline | `config/servus/codes/treasury.yml`, `iron_bank.yml` | `spec/services/iron_bank/loans/request_spec.rb` — "is refused when it breaks the catalog entry's data schema" |
| Entry key `data` | absent: data unchecked | `config/servus/codes/shared.yml` (`record_not_found`) | `spec/services/iron_bank/loans/request_spec.rb` — "lets through a listed shared decline that carries no house" |
| Groups | one level | `config/servus/codes/treasury.yml`, `citadel.yml` (`stacks_forbidden`, `sigil_unrecorded`), `ravens.yml` (`no_recipients`) | `spec/codes/catalog_spec.rb` — "finds a full code from anywhere" |
| Groups | nested | `config/servus/codes/iron_bank.yml` (`iron_bank.loans.*`) | `spec/codes/catalog_spec.rb` — "finds a code nested two groups deep by its full path"; `spec/services/iron_bank/loans/request_spec.rb` — "is named by its full code", "matches its inner group and its outer group" |
| Top-level codes | no group | `config/servus/codes/shared.yml` (`record_not_found`, `upstream_timeout`, `quorum_not_met` …) | `spec/codes/catalog_spec.rb` — "finds a top-level code by its name, which is its full code" |
| Entry key `description` | never in a response body (envelope, debug page, public page, SSE) | `config/servus/codes/proving_http.yml` | `spec/requests/proving_http/kinds_spec.rb` — "never shows the catalog's description"; `spec/requests/proving_http/handlers_spec.rb` — "leaves the catalog's description out…"; `spec/requests/proving_http/streaming_spec.rb` — "never sends the catalog's description" |

### Kinds

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| Default kinds | 20, each with a status (no `invalid`: `unprocessable` is the 422) | `config/servus/codes/*.yml` (`kind: conflict` …) | `spec/codes/catalog_spec.rb` — "include the defaults, each with an HTTP status" |
| `kinds:` | a new kind | `config/servus/codes/shared.yml` (`attainted: 451`) | `spec/codes/catalog_spec.rb` — "include the one this app adds"; `spec/requests/treasury_transfers_spec.rb` — "responds with the status the catalog gives the kind" |
| `kinds:` | a default's status changed | `config/servus/codes/shared.yml` (`timeout: 504`) | `spec/codes/catalog_spec.rb` — "take a new status for a default" |
| `kinds:` | declared in several files | `config/servus/codes/shared.yml` (the app keeps them in one file) | `spec/codes/catalog_spec.rb` — "merges the kinds of every file" |
| `Kinds#status` | status of a kind | `app/controllers/citadel/records_controller.rb`, `treasury/transfers_controller.rb` (`status_of`) | `spec/requests/citadel_records_spec.rb` — "responds 409" |
| `Kinds#known?` | true / false | No app use by nature: the loader asks it | `spec/codes/catalog_spec.rb` — "include the one this app adds"; "do not know a name nobody declared" |
| `Kinds#names`, `#to_h` | list every kind | No app use by nature: introspection for docs | `spec/codes/catalog_spec.rb` — "can be listed" |
| Every kind's status | every default, `attainted`, custom 418 and 499, through `rescue_from Servus::Error` (API) | `app/controllers/proving/http/kinds_controller.rb`, `config/servus/codes/proving_http.yml` | `spec/requests/proving_http/kinds_spec.rb` — "answers a ... decline with ... and the reason as JSON" |
| Every kind's status | a Base controller with no `rescue_from`: Rails' debug page and public page | `app/controllers/proving/http/plain_kinds_controller.rb` | `spec/requests/proving_http/kinds_spec.rb` — "a Base controller with no rescue_from"; "tells a JSON client only the status, not the code or the message" |

### Looking up a code

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `Servus::Codes.build` | full code | every `decline(:code)`, e.g. `app/services/iron_bank/collect_debt/service.rb` | `spec/codes/catalog_spec.rb` — "finds a full code from anywhere"; `spec/services/iron_bank/collect_debt_spec.rb` — "is named in full by the service" |
| Short code | not looked up, even from inside its group | No app use by nature (it is a mistake) | `spec/codes/catalog_spec.rb` — "does not find a short code, even from inside its group" |
| Relative dotted code | not looked up | No app use by nature (it is a mistake) | `spec/codes/catalog_spec.rb` — "does not find a dotted code relative to the namespace" |
| `UnknownCodeError` | misspelt code, "Did you mean" | No app use by nature (a mistake) | `spec/codes/catalog_spec.rb` — "raises, and suggests the code it was probably meant to be" |
| `UnknownCodeError` | a short name: every full code ending in it suggested | No app use by nature | `spec/codes/catalog_spec.rb` — "suggests every code with that short name" |
| `UnknownCodeError` | free text in the code's place | No app use by nature | `spec/codes/catalog_spec.rb` — "raises for a String in the code's place" |
| `UnknownCodeError` | raised from inside a service | No app use by nature | `spec/codes/catalog_spec.rb` — "raises from inside a service the same way" |
| `UnknownCodeError` | a kind in the code's place | No app use by nature | `spec/codes/catalog_spec.rb` — "raises for a kind in the code's place, and says it is a kind" |

### Messages

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| Source 1 | `message:` at the decline | `app/services/iron_bank/loans/request/service.rb` (`plea`) | `spec/services/iron_bank/loans/request_spec.rb` — "is the one given to decline, when there is one"; `spec/codes/message_spec.rb` — "is not read at all when the decline brings its own message" |
| Source 2 | I18n `servus.codes.<code>`, interpolated | `config/locales/en.yml` | `spec/services/iron_bank/loans/request_spec.rb` — "comes from I18n, interpolated with the decline's data" |
| Source 2 over 3 | I18n ahead of the catalog message | `config/locales/en.yml` + `config/servus/codes/iron_bank.yml` (`defaulted`) | `spec/services/iron_bank/loans/request_spec.rb` — "prefers I18n to the catalog entry's message" |
| Source 3 | catalog String | `config/servus/codes/iron_bank.yml` | `spec/services/iron_bank/loans/request_spec.rb` — "is the catalog entry's when I18n has none" |
| Source 3 | catalog String with `%{}` | `config/servus/codes/treasury.yml` | `spec/codes/message_spec.rb` — "is filled from the decline's data" |
| Source 2 | translation in a locale file, current locale | `config/locales/es.yml` (`citadel.vault_sealed`) | `spec/codes/message_spec.rb` — "is read in the current locale" |
| Source 2 → 3 | no translation in the current locale: the catalog String | `config/servus/codes/ledger.yml` (`vault_sealed`, no Spanish) | `spec/codes/message_spec.rb` — "falls back to the catalog's message in a locale with no translation" |
| Source 3 | a Hash of locales refused | No app use by nature: translations go in `config/locales` | `spec/codes/message_spec.rb` — "is refused in the catalog as a Hash of locales" |
| Source 4 | the kind in words | `config/servus/codes/iron_bank.yml` (`frozen`) | `spec/services/iron_bank/loans/request_spec.rb` — "is the kind in words when there is no message at all" |
| Lazy resolution | resolved when read, in the reader's locale | `config/locales/es.yml` | `spec/services/iron_bank/loans/request_spec.rb` — "is resolved in the reader's locale, when it is read"; `spec/codes/message_spec.rb` — "is resolved each time it is read" |
| Missing interpolation | template names data the decline lacks | No app use by nature: every interpolating entry requires its data | `spec/codes/message_spec.rb` — "raises when the decline did not carry it" |
| Message | I18n-only, Spanish over the catalog's English, English fallback, the reader's locale | `config/locales/proving_services.en.yml`, `config/locales/proving_services.es.yml` | `spec/services/proving/services/outcomes_spec.rb` — "is the Spanish translation of an I18n-only message", "is the Spanish translation over the catalog's English", "follows the locale of the reader, not of the call" |

### Invalid catalogs, and declines that name no code

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `DuplicateCodeError` | one code in two files | No app use by nature (a broken catalog) | `spec/codes/catalog_spec.rb` — "refuses a code declared twice, and names both files" |
| `UnknownKindError` | entry with an undefined kind | No app use by nature | `spec/codes/catalog_spec.rb` — "refuses an entry whose kind is not defined, and lists the kinds that are" |
| `InvalidCatalogError` | parent of both | No app use by nature | `spec/codes/catalog_spec.rb` — "raises both as InvalidCatalogError" |
| Failed reload | last good catalog kept | No app use by nature | `spec/codes/catalog_spec.rb` — "keeps the last good catalog when a reload fails" |
| `rescue_from use:` | a catalogued code | `app/services/application_service.rb` (`upstream_timeout`) | `spec/codes/catalog_spec.rb` — "is the catalogued code a rescue_from names" |
| `rescue_from use:` | a kind refused | No app use by nature | `spec/codes/catalog_spec.rb` — "is refused for a rescue_from that names a kind" |

### Exceptions and Servus::Error

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `Servus::ValidationError` | parent of the schema exceptions | `app/controllers/api_controller.rb` (rescues `InvalidArgumentsError`) | `spec/errors/exceptions_spec.rb` — "is the parent of every schema exception" |
| `InvalidArgumentsError` | arguments break the schema | `app/controllers/api_controller.rb` | `spec/errors/exceptions_spec.rb` — "is raised for arguments that break the arguments schema"; `spec/requests/treasury_transfers_spec.rb` — "arguments that fail the schema responds 422" |
| `InvalidResultError` | result breaks the result schema | `app/services/iron_bank/terms/service.rb` (result schema) | `spec/errors/exceptions_spec.rb` — "is raised for a result that breaks the result schema" |
| `InvalidResultError` | decline data breaks the catalog entry | `config/servus/codes/iron_bank.yml` | `spec/errors/exceptions_spec.rb` — "is raised for decline data that breaks the catalog entry" |
| `InvalidStreamError` | stream value breaks the stream schema | `app/services/ledger/stream_entries/service.rb` | `spec/errors/exceptions_spec.rb` — "is raised for a stream value that breaks the stream schema" |
| `InvalidEventError` | payload breaks the event schema | `app/events/gold_transferred_event.rb` | `spec/errors/exceptions_spec.rb` — "is raised for a payload that breaks the event's schema" |
| `SchemaRequiredError` | no payload schema where one is required | `config/initializers/servus.rb` (`require_event_payload_schema`) | `spec/errors/exceptions_spec.rb` — "is raised for an event with no payload schema, where one is required" |
| `InitializerDefinedError` | a service or guard writes its own `initialize` | none: every service and guard is built from its arguments schema | `spec/errors/exceptions_spec.rb` — "is raised for a service that defines initialize", "is raised for a guard that defines initialize" |
| `Servus::Error.for` | subclass of the reason's kind | `app/controllers/treasury/transfers_controller.rb` (`rescue_from Servus::Error::Unavailable`) | `spec/errors/exceptions_spec.rb` — "is built from a declined response, as the subclass of its kind" |
| `Error.for` | subclass for a custom kind | `config/servus/codes/shared.yml` | `spec/codes/catalog_spec.rb` — "are what Servus::Error answers with" |
| `Error#response`, `#reason`, `#status` | readers | `app/controllers/api_controller.rb` | `spec/errors/exceptions_spec.rb` — "carries the response, its reason and the status of the kind" |
| `Error#message` | the reason's `to_s` | No app use by nature: what a backtrace shows | `spec/errors/exceptions_spec.rb` — "reads as the reason does" |
| `Error.statuses` | class name → status, for Rails | No app call by nature: the railtie reads it | `spec/errors/exceptions_spec.rb` — "lists the status of every kind's subclass" |
| `error!` | raises `Servus::Error` | `app/services/ravens/dispatch_message/service.rb` | `spec/errors/exceptions_spec.rb` — "is what error! raises" |
| `rescue_from` (service) | `use:` a code | `app/services/application_service.rb` | `spec/errors/rescue_from_spec.rb` — "declines with the code, and the kind and message of its entry" |
| `rescue_from` (service) | `use:` a code of another kind; a kind refused | `app/services/application_service.rb` (`upstream_timeout`) | `spec/errors/rescue_from_spec.rb` — "declines with the code, of its entry's kind"; "refuses a kind in the code's place" |
| `rescue_from` (service) | block form, with data | `app/services/application_service.rb` (`RecordInvalid`) | `spec/errors/rescue_from_spec.rb` — "declines with what the block returned"; "carries the data the block gave it" |
| `rescue_from` (service) | exception kept on `cause` | `app/services/application_service.rb` | `spec/errors/rescue_from_spec.rb` — "keeps the exception on the reason" |
| `rescue_from` (service) | inherited, and added to | `app/services/application_service.rb` | `spec/errors/rescue_from_spec.rb` — "gives every service the declarations of ApplicationService"; "lets a service add its own" |
| `rescue_from` (service) | undeclared exception | No app use by nature | `spec/errors/rescue_from_spec.rb` — "an exception nothing declares is raised" |
| `error!` in a request | skips `on.decline`; answered by `rescue_from` or Rails | `app/services/proving/http/summon_by_raven/service.rb` | `spec/requests/proving_http/rescue_from_spec.rb` — "never reaches the action's on.decline…"; `spec/requests/proving_http/kinds_spec.rb` — "a service that raises with error!" |
| `InvalidArgumentsError` | API and Base, local and public, rescued with an own body | `app/controllers/proving/http/plain_kinds_controller.rb`, `app/controllers/proving/http/rescuing_controller.rb` | `spec/requests/proving_http/invalid_arguments_spec.rb` (all) |

### Controllers: call_service and its handlers

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `call_service` | no params | `app/controllers/iron_bank/loans_controller.rb#terms` | `spec/requests/iron_bank_loans_spec.rb` — "calls a service that takes no arguments" |
| `call_service` | permitted `ActionController::Parameters`, String keys | `app/controllers/iron_bank/loans_controller.rb#create` | `spec/requests/iron_bank_loans_spec.rb` — "passes permitted params to the service as keywords"; "leaves out what was not permitted" |
| `call_service` | a Hash | `app/controllers/treasury/transfers_controller.rb` | `spec/requests/treasury_transfers_spec.rb` — "a completed transfer responds 201" |
| `call_service` | keywords | `app/controllers/ledger/entries_controller.rb` | `spec/requests/ledger_entries_spec.rb` — "sends each value through the action's block" |
| `call_service` | no block: returns the data | `app/controllers/treasury/transfers_controller.rb#tribute` | `spec/requests/treasury_transfers_spec.rb` — "moves the gold, then sends the raven" |
| `call_service` | no block, decline: raises, later calls skipped | `app/controllers/treasury/transfers_controller.rb#tribute` | `spec/requests/treasury_transfers_spec.rb` — "sends no raven when the transfer declines" |
| `call_service` | no handlers, template render, `@result` | `app/controllers/citadel/houses_controller.rb` | `spec/requests/citadel_houses_spec.rb` — "renders the action's template"; "gives the view the response in @result" |
| `on.complete` | renders | `app/controllers/treasury/transfers_controller.rb` | `spec/requests/treasury_transfers_spec.rb` — "returns the service's result data" |
| `on.complete` | returns a value (`&:entry`) | `app/controllers/ledger/postings_controller.rb` | `spec/requests/ledger_postings_spec.rb` — "renders the value on.complete returned" |
| `on.decline` | a code | `app/controllers/treasury/transfers_controller.rb` | `spec/requests/treasury_transfers_spec.rb` — "responds with the status the handler chose" |
| `on.decline` | a group | `app/controllers/treasury/transfers_controller.rb` | `spec/requests/treasury_transfers_spec.rb` — "is handled by the group's handler" |
| `on.decline` | `kind:` | `app/controllers/citadel/records_controller.rb` (`kind: :not_found`) | `spec/requests/citadel_records_spec.rb` — "is answered by the handler for its kind" |
| `on.decline` | several codes | `app/controllers/iron_bank/loans_controller.rb` (`:"iron_bank.loans.declined", :"iron_bank.frozen"`) | `spec/requests/iron_bank_loans_spec.rb` — "runs for the first name"; "runs for the second name" |
| `on.decline` | no name: every decline | `app/controllers/citadel/records_controller.rb` | `spec/requests/citadel_records_spec.rb` — "renders this controller's envelope rather than ApiController's"; "is answered from its kind" (`citadel.stacks_forbidden`) |
| `on.decline` | first match wins | `app/controllers/treasury/transfers_controller.rb` | `spec/requests/treasury_transfers_spec.rb` — "is not passed on to the group's handler" |
| `on.decline` | returns a value, action carries on | `app/controllers/ledger/postings_controller.rb` | `spec/requests/ledger_postings_spec.rb` — "uses the handler's value in place of the data" |
| Unhandled decline | raised to `rescue_from Servus::Error` | `app/controllers/api_controller.rb` | `spec/requests/treasury_transfers_spec.rb` — "is answered by ApiController with the status of its kind"; `spec/requests/iron_bank_loans_spec.rb` — "does not run for a decline it does not name" |
| Unhandled decline | `rescue_from` one kind's subclass | `app/controllers/treasury/transfers_controller.rb` | `spec/requests/treasury_transfers_spec.rb` — "is rescued by the handler for its kind's subclass"; "leaves other kinds to ApiController" |
| Unhandled decline | no `rescue_from`: Rails answers with the kind's status | `app/controllers/citadel/houses_controller.rb` | `spec/requests/citadel_houses_spec.rb` — "answers a not_found decline with a 404"; "answers a conflict decline with a 409" |
| Unhandled decline | custom kind's status registered with Rails | `app/controllers/treasury/payments_controller.rb` | `spec/requests/treasury_payments_spec.rb` — "is answered by Rails with the status of a custom kind" |
| A handler that renders | ends the action, `after_action` still runs | `app/controllers/ledger/postings_controller.rb` | `spec/requests/ledger_postings_spec.rb` — "runs nothing after call_service"; "still runs after_action" |
| `respond_to` in handlers | html and json in `on.complete` | `app/controllers/treasury/payments_controller.rb` | `spec/requests/treasury_payments_spec.rb` — "renders a page for the form"; "renders JSON for the API client" |
| `respond_to` in handlers | in `on.decline` | `app/controllers/treasury/payments_controller.rb` | `spec/requests/treasury_payments_spec.rb` — "a decline the handler has a branch for renders that branch" |
| `respond_to` in handlers | no branch for the format | `app/controllers/treasury/payments_controller.rb` | `spec/requests/treasury_payments_spec.rb` — "is answered as the decline, not as an unknown format" |
| `call_service` | no block for the first service, handlers for the second | `app/controllers/citadel/summons_controller.rb` | `spec/requests/citadel_summons_spec.rb` — "responds 202 with no body"; "ran the second service" |
| `call_service` | the first service declines: raised, the second never runs | `app/controllers/citadel/summons_controller.rb` | `spec/requests/citadel_summons_spec.rb` — "never runs the second"; "raises the first service's decline" |
| `InvalidArgumentsError` in a request | rescued once, 422 | `app/controllers/api_controller.rb` | `spec/requests/iron_bank_loans_spec.rb` — "answers parameters the schema refuses with a 422" |
| `raise_service_error` matcher | code, group, `kind:`, any, mismatch | No app use by nature: a spec matcher | `spec/requests/citadel_houses_spec.rb` — "raises a decline that matches its code" … "does not match a decline of another kind" |
| `on.decline` | several kinds; a code and a kind together | `app/controllers/proving/http/handlers_controller.rb` | `spec/requests/proving_http/handlers_spec.rb` — "matches any of several kinds", "matches the code", "matches the kind, for a code it does not name" |
| `on.decline` | a catch-all written first shadows later handlers | same | `spec/requests/proving_http/handlers_spec.rb` — "takes them all when it is written first…" |
| `on.decline` | an unknown code or kind, refused before the service runs | same | `spec/requests/proving_http/handlers_spec.rb` — "raises Servus::Codes::UnknownCodeError for a misspelt code…", "raises ArgumentError for an unknown kind", "is found before the service runs" |
| `call_service` | no block, no render, API controller → 204 | same (`silent`) | `spec/requests/proving_http/handlers_spec.rb` — "answers 204 No Content for a completed call" |
| Optional step | the decline still logged | same (`optional`) | `spec/requests/proving_http/handlers_spec.rb` — "still logs the decline" |
| Strong params → schema | nested object, array, JSON vs form, null, `wrap_parameters`, missing root, extra key, unpermitted | `app/controllers/proving/http/petitions_controller.rb` | `spec/requests/proving_http/strong_params_spec.rb` (all) |
| `default_context` | not in `before_action`, `around_action` or `after_action`; a no-current-user controller; nil, raising, correlation-naming and controller-method lambdas; concurrency | `app/controllers/proving/http/context_controller.rb`, `app/controllers/proving/http/open_gate_controller.rb` | `spec/requests/proving_http/default_context_spec.rb` (all) |
| A composed service over HTTP | a group handler; an unhandled decline; `error!` → 500 with rollback; invalid arguments → 422 | `app/controllers/proving/services/tithes_controller.rb` | `spec/requests/proving_services_tithes_spec.rb` — "is handled by the action's on.decline for the group", "takes no tithe from any vault", "answers arguments that break the schema with a 422, writing nothing" |

### Controllers: streaming

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `stream_body` | `content_type:` | `app/controllers/ledger/entries_controller.rb#index` | `spec/requests/ledger_entries_spec.rb` — "has the content type the action chose" |
| `stream_body` | serializer block | `app/controllers/ledger/entries_controller.rb#index` | `spec/requests/ledger_entries_spec.rb` — "sends each value through the action's block" |
| `stream_body` | `Last-Modified` set, no ETag buffering | `app/controllers/ledger/entries_controller.rb#index` | `spec/requests/ledger_entries_spec.rb` — "is not buffered to compute an ETag" |
| `stream_body` | decline part-way through | `app/controllers/ledger/entries_controller.rb#index` | `spec/requests/ledger_entries_spec.rb` — "as a response body ends the body where the stream ended" |
| `stream_sse` | `event:` named | `app/controllers/ledger/entries_controller.rb#events` | `spec/requests/ledger_entries_spec.rb` — "is an event stream"; "sends an event per value" |
| `stream_sse` | no `event:` | `app/controllers/ledger/entries_controller.rb#feed` | `spec/requests/ledger_entries_spec.rb` — "with no event name sends unnamed events" |
| `stream_sse` | decline part-way: `decline` event with `reason.to_h` | `app/controllers/ledger/entries_controller.rb#events`, `#feed` | `spec/requests/ledger_entries_spec.rb` — "ends with the reason"; "as unnamed server-sent events ends with a named decline event" |
| Decline before the stream | ordinary decline response | `app/controllers/ledger/entries_controller.rb` | `spec/requests/ledger_entries_spec.rb` — "is answered like any other decline" |
| `stream_sse` | decline before the first value; undeclared exception part-way (no `decline` event); String values; context in the Live thread | `app/controllers/proving/http/watch_controller.rb` | `spec/requests/proving_http/streaming_spec.rb` — "server-sent events" |
| Stream context | the producer runs in the action's context, with the call as its cause, also for `stream_body` read after the action | `app/controllers/proving/http/watch_controller.rb`, `app/controllers/proving/http/watch_log_controller.rb` | `spec/requests/proving_http/streaming_spec.rb` — "reaches the stream's producer", "makes the call that returned the stream the cause of what the stream does" |
| Streaming over a real server | SSE chunked, no-cache, no ETag; `stream_body` `Last-Modified` | `app/controllers/proving/http/watch_controller.rb`, `app/controllers/proving/http/watch_log_controller.rb` | `spec/requests/proving_http/streaming_spec.rb` — "over a real server" |
| `stream_body` | a decline part-way is logged | `app/controllers/proving/http/watch_log_controller.rb` | `spec/requests/proving_http/streaming_spec.rb` — "is logged, as the docs promise" |

### Servus::Stream and its writer

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `stream { \|out\| }` | a completed response whose data is a Stream | `app/services/ledger/stream_entries/service.rb` | `spec/services/ledger/stream_entries_spec.rb` — "completes, with a stream as its data" |
| Laziness | nothing runs until read | `app/services/ledger/stream_entries/service.rb` | `spec/services/ledger/stream_entries_spec.rb` — "reads nothing until the stream is read"; "reads the ledger when the stream is read" |
| `Stream#each` / Enumerable | `to_a`, `map`, `first`, `lazy` | `app/controllers/ledger/entries_controller.rb` (the helpers read it) | `spec/services/ledger/stream_entries_spec.rb` — "is Enumerable"; "stops early when the reader has had enough"; "can be read lazily" |
| `out <<` | write a value | `app/services/ledger/stream_entries/service.rb` | `spec/services/ledger/stream_entries_spec.rb` — "yields each value the service wrote" |
| `Stream#reason` | nil on a clean end | `app/controllers/ledger/entries_controller.rb` (read by `stream_sse`) | `spec/services/ledger/stream_entries_spec.rb` — "has no reason when it ends cleanly" |
| `decline` in the stream block | full code | `app/services/ledger/stream_entries/service.rb` (`decline(:"ledger.vault_sealed")`) | `spec/services/ledger/stream_entries_spec.rb` — "leaves the decline on stream.reason"; "keeps what was read before it" |
| `decline` in the stream block | code with `data:` and catalog message | No app use: the app's stream declines with no data | `spec/streaming/stream_validation_spec.rb` — "declines with a catalog code, its data and its message" |
| `decline` in the stream block | code with a `message:` of its own | No app use: the app uses the catalog message | `spec/streaming/stream_validation_spec.rb` — "declines with a message of its own in place of the catalog's" |
| `decline` in the stream block | data checked against the entry | `config/servus/codes/ravens.yml` (`unreachable`) | `spec/streaming/stream_validation_spec.rb` — "checks the decline's data against the catalog entry" |
| `decline` in the stream block | ends the stream | `app/services/ledger/stream_entries/service.rb` | `spec/streaming/stream_validation_spec.rb` — "ends the stream: nothing after it is written" |
| `decline` before `stream` | a decline, not a stream | `app/services/ledger/stream_entries/service.rb` | `spec/services/ledger/stream_entries_spec.rb` — "is a decline, not a stream" |
| Exception in the producer | mapped by `rescue_from` onto `stream.reason` | `app/services/application_service.rb` | `spec/services/ledger/stream_entries_spec.rb` — "ends the stream with the decline rescue_from declares" |
| Exception in the producer | undeclared: propagates | No app use by nature | `spec/streaming/stream_validation_spec.rb` — "an exception nothing declares propagates to whoever is reading" |
| Exception in the reader | reaches the reader, not `rescue_from` | `app/controllers/ledger/entries_controller.rb` (the reader) | `spec/services/ledger/stream_entries_spec.rb` — "reaches the reader, not the service's rescue_from" |
| `schema stream:` | value checked where written | `app/services/ledger/stream_entries/service.rb` | `spec/streaming/stream_validation_spec.rb` — "raises Servus::InvalidStreamError where it is written"; "is a Servus::ValidationError, like every other schema failure" |
| `stream_validation` | `:all` | `app/services/ledger/stream_entries/service.rb` | `spec/streaming/stream_validation_spec.rb` — "checks every value" |
| `stream_validation` | `:first` | none: the app keeps the default | `spec/streaming/stream_validation_spec.rb` — "checks only the first"; "still refuses a wrong first value" |
| `stream_validation` | `:off` | No app use: the app's one stream checks everything | `spec/streaming/stream_validation_spec.rb` — "checks nothing" |
| `config.stream_validation` | default, and overridden per service | `app/services/ledger/stream_entries/service.rb` (its own `stream_validation`) | `spec/streaming/stream_validation_spec.rb` — "is the default for a service that does not choose"; "is :first unless the app says otherwise"; "is overridden by a service's stream_validation" |
| `Writer#written` | count of values | No app call by nature: reported in `stream.servus` | `spec/instrumentation/notifications_spec.rb` — "carries the service and how many values were written" |
| `stream` | runs on every read; the reason cleared on the next read; reader exceptions reach the reader | `app/services/proving/services/roll_call/service.rb` | `spec/services/proving/services/streams_spec.rb` — "runs again on every read, seeing what changed in between", "clears the reason on a read that reaches the end", "one the reader raises reaches the reader, not the service's rescue_from" |
| `stream` | `error!`; a rescued exception; an undeclared one; a `rescue_from` block that returns `complete` | none: spec-only services | `spec/services/proving/services/streams_spec.rb` — "exceptions in a stream" |
| `stream` | a reader's exception rolls back a transaction around the writes | none: spec-only service | `spec/services/proving/services/streams_spec.rb` — "rolls back what it wrote when the reader raises", "keeps what it wrote when the reader reads to the end" |
| `stream_validation` | `:first` / `:all` / `:off`, inherited, `config` default for each, the service's own wins, an unknown mode refused | `app/services/proving/services/roll_call/service.rb` | `spec/services/proving/services/streams_spec.rb` — "stream validation"; "refuses a stream_validation mode it does not know, rather than checking nothing" |

### Notifications

The app subscribes to none of these by nature: they are for tracers and metrics. Each is sent by app code named in "Used in".

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `call.servus` | sent once per call | `app/services/treasury/transfer_gold/service.rb` (the call observed) | `spec/instrumentation/notifications_spec.rb` — "is sent once around every call" |
| `call.servus` | payload `service`, `args`, `response` | same | `spec/instrumentation/notifications_spec.rb` — "carries the service, its arguments and the response" |
| `call.servus` | `outcome: :complete` | same | `spec/instrumentation/notifications_spec.rb` — "is :complete for a completed call" |
| `call.servus` | `outcome: :decline` | same (`decline`) | `spec/instrumentation/notifications_spec.rb` — "is :decline for a decline" |
| `call.servus` | `outcome: :decline` for a guard's decline | same (`SufficientGoldGuard`) | `spec/instrumentation/notifications_spec.rb` — "is :decline when a guard refused" |
| `call.servus` | `outcome: :decline` from `rescue_from` | `app/services/application_service.rb` | `spec/instrumentation/notifications_spec.rb` — "is :decline for an exception rescue_from turned into one" |
| `call.servus` | `outcome: :exception`, no response | `app/services/treasury/transfer_gold/service.rb` (schema) | `spec/instrumentation/notifications_spec.rb` — "is :exception when the call raised" |
| `call.servus` | arguments filtered | `config/initializers/servus.rb` (`log_filter_parameters`) | `spec/instrumentation/notifications_spec.rb` — "filters sensitive arguments" |
| `call.servus` | `id`, `causation_id`, `correlation_id` | `app/services/iron_bank/collect_debt/service.rb` (nested calls) | `spec/instrumentation/notifications_spec.rb` — "carries the call tree: id, causation_id and correlation_id" |
| `call.servus` | `db_queries`, `db_cached_queries`, `db_runtime_ms`, `duration_ms` | `app/services/treasury/transfer_gold/service.rb` | `spec/instrumentation/notifications_spec.rb` — "carries the database work the call did" |
| `stream.servus` | sent on read, not on call | `app/services/ledger/stream_entries/service.rb` | `spec/instrumentation/notifications_spec.rb` — "is not sent by the call" |
| `stream.servus` | payload `service`, `written`, `reason: nil` | same | `spec/instrumentation/notifications_spec.rb` — "carries the service and how many values were written" |
| `stream.servus` | `reason` of a declined stream | same (`decline` in the stream block) | `spec/instrumentation/notifications_spec.rb` — "carries the reason of a stream that declined" |
| `enqueue.servus` | payload `service`, `args`, `job` | `app/services/ravens/dispatch_message/service.rb` (`call_async`) | `spec/instrumentation/notifications_spec.rb` — "carries the service, its arguments and the job" |
| `emit.servus` | `payload` and `metadata` | `app/events/raven_requested_event.rb` | `spec/instrumentation/notifications_spec.rb` — "carries the payload, and the metadata with the event's name" |
| `emit.servus` | one per event a service emits | `app/services/treasury/transfer_gold/service.rb` (`emits`) | `spec/instrumentation/notifications_spec.rb` — "is sent for each event a service emits" |
| `call.servus` per request | the nested call caused by the action's call; order against `process_action`; `error!` → `:exception` | `app/services/proving/http/petition/service.rb` | `spec/requests/proving_http/notifications_spec.rb` (all) |
| `call.servus` | every key; start vs finish; cached queries; a `throw` through the call | `app/services/proving/tooling/inspect_vault/service.rb`, `app/services/proving/tooling/herald/service.rb` | `spec/proving/tooling/notifications_spec.rb` (all) |
| `stream.servus` | the reader's exception as `exception_object`, with no count | `app/services/proving/tooling/count_coins/service.rb` | `spec/proving/tooling/notifications_spec.rb` — "carries the exception of a reader that raised, and no count" |

### Generators

Generators write into a new app, so the demo has no app-side "use" by nature; the cell names what in the demo has the generated shape.

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `servus:install` | catalog at the default path | `config/servus/codes/` (the demo's split form of it) | `spec/generators/servus_generators_spec.rb` — "writes the code catalog where Servus reads it by default"; "writes a catalog that loads" |
| `servus:install` | initializer, everything commented | `config/initializers/servus.rb` | `spec/generators/servus_generators_spec.rb` — "writes an initializer that parses and sets nothing" |
| `servus:service` | namespaced name | `app/services/*/*/service.rb` | `spec/generators/servus_generators_spec.rb` — "nests the class in a module for each part of its name" |
| `servus:service` | `name:type` and bare `name` parameters | `app/services/iron_bank/terms/service.rb` (same shape) | `spec/generators/servus_generators_spec.rb` — "writes a parameter's type into the arguments schema"; "generates a service that works" |
| `servus:service` | spec file | `spec/services/**` | `spec/generators/servus_generators_spec.rb` — "writes the spec beside the other service specs" |
| `servus:service` | `config.services_dir`, `config.tests_dir` | none: the app keeps the default | `spec/generators/servus_generators_spec.rb` — "follows config.services_dir and config.tests_dir" |
| `servus:event` | namespaced | `app/events/**` | `spec/generators/servus_generators_spec.rb` — "servus:event keeps the namespace in the path and nests the class in it" |
| `servus:event` | name already ending in `Event` | `app/events/**` | `spec/generators/servus_generators_spec.rb` — "servus:event does not repeat a suffix the name already has" |
| `servus:guard` | namespaced | `app/guards/**` | `spec/generators/servus_generators_spec.rb` — "servus:guard keeps the namespace in the path and nests the class in it" |
| `servus:guard` | name already ending in `Guard` | `app/guards/**` | `spec/generators/servus_generators_spec.rb` — "servus:guard does not repeat a suffix the name already has" |
| `servus:guard` | the generated guard works: `verify`, `passes?`, `enforce!` | `app/guards/**` | `spec/generators/servus_generators_spec.rb` — "generates a guard that works" |
| `servus:event`, `servus:guard` | `config.events_dir`, `config.guards_dir` | none: the app keeps the default | `spec/generators/servus_generators_spec.rb` — "follows config.events_dir and config.guards_dir" |
| `--no-docs` | service | No app use by nature: the demo is the documented form | `spec/generators/servus_generators_spec.rb` — "leaves the comments out of a service, and keeps its schema" |
| `--no-docs` | guard and event | No app use by nature | `spec/generators/servus_generators_spec.rb` — "leaves the comments out of a guard and an event" |
| `rails destroy` | removes what was generated | No app use by nature | `spec/generators/servus_generators_spec.rb` — "bin/rails destroy removes what the generator wrote" |
| All generators | output parses, deep namespaces | No app use by nature | `spec/generators/servus_generators_spec.rb` — "everything they write parses" |
| Generators | `bin/rails g` in the app; the generated code works; moved dirs; `servus:install --force`; a generated guard spec with typed parameters fails until its `let`s are filled in | none by nature | `spec/proving/tooling/generators_in_app_spec.rb` (all) |

### Manifest, boot and reload

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `Servus.manifest` | every entry kind, `find`; ActiveJob's default queue by name | `app/services/proving/tooling/herald/service.rb`, `app/events/proving/tooling/proclamation_read_event.rb` | `spec/proving/tooling/manifest_spec.rb` — "shows the queue its job runs on", and the rest of the file |
| `rails servus:manifest` / `servus:describe` | in-process and as `bin/rails` | none by nature: rake tasks from the gem | `spec/proving/tooling/manifest_spec.rb` — "bin/rails servus:*, run for real" |
| Production boot / `zeitwerk:check` | eager load, jobs, events, statuses | `config/environments/production.rb` | `spec/proving/tooling/boot_and_reload_spec.rb` — "a production boot", "bin/rails zeitwerk:check" |
| Workers must eager-load | `ActiveJob::UnknownJobClassError` without it | `app/services/proving/tooling/herald/service.rb` | `spec/proving/tooling/boot_and_reload_spec.rb` — "a worker that runs a job another process enqueued" |
| Reload | a file changes before a request; the console's `reload!`; an environment other than development | `config/environments/development.rb` | `spec/proving/tooling/boot_and_reload_spec.rb` — "when a file changes before a request", "with reload! in the console", "keeps every Event class registered once" |
| Reload | the new schema, the guard's new rule and the new catalog entry | `config/environments/development.rb` | `spec/proving/tooling/boot_and_reload_spec.rb` — "enforces the new schema, the guard's new rule and the new catalog entry" |

### RuboCop plugin

| Feature | Option / form | Used in | Proven by |
| --- | --- | --- | --- |
| `plugins: - servus` | `Servus/KnownCode` reading the app's catalog | `app/controllers/proving/http/handlers_controller.rb` (its misspelt handler code) | `spec/proving/tooling/rubocop_plugin_spec.rb` — "finds only the misspelt handler code in the app" |
| `plugins: - servus` | `Servus/NoInitialize` | none: no service or guard writes `initialize` | `spec/proving/tooling/rubocop_plugin_spec.rb` — "finds no service or guard that writes initialize" |
| `plugins: - servus` | `Servus/UncheckedResponse`, turned on | `app/services/proving/http/petition/service.rb` (reads `ReadContext`'s data straight off the call) | `spec/proving/tooling/rubocop_plugin_spec.rb` — "finds the one response read without a check, with Servus/UncheckedResponse on" |
