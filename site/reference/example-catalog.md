# Example Code Catalog

Every example in these docs declines, or raises with `error!`, with a code from this one [code catalog](/features/code-catalog). It belongs to the treasury of a small payments app: accounts hold gold dragons, transfers move them, and a ledger records every move.

A page that shows part of the catalog shows these same entries. A code that is not here appears only where a page shows what happens to a code that is not in the catalog, and the page says so.

## The catalog

The catalog is split by domain into four files, read together with a glob:

```ruby
# config/initializers/servus.rb
Servus.configure do |config|
  config.codes_path = "config/servus/codes/**/*.yml"
end
```

The same entries in one `config/servus/codes/codes.yml` make the same catalog.

```yaml
# config/servus/codes/legal.yml
kinds:
  legal_hold: 451

codes:
  account_frozen:
    kind: legal_hold
    description: A court order has frozen the account. Nothing moves in or out until it is lifted.
    message: "This account is frozen by court order"
```

```yaml
# config/servus/codes/treasury.yml
codes:
  treasury:
    account_not_found:
      kind: not_found
      message: "Account not found"

    account_closed:
      kind: conflict
      message: "Account %{number} is closed"
      data:
        type: object
        required: [number]
        properties:
          number: { type: string }

    account_suspended:
      kind: forbidden
      message: "Account %{number} is suspended"
      data:
        type: object
        required: [number]
        properties:
          number: { type: string }

    same_account:
      kind: unprocessable
      message: "Cannot transfer to the same account"

    invalid_amount:
      kind: unprocessable
      message: "The amount must be a whole number of gold dragons above zero"

    insufficient_funds:
      kind: unprocessable
      description: The source account cannot cover the transfer.
      message: "Only %{available} gold dragons available"
      data:
        type: object
        required: [available]
        properties:
          available: { type: integer }
          required: { type: integer }

    invalid_transfer:
      kind: unprocessable
      description: The transfer record failed its ActiveRecord validations.
      message: "The transfer is invalid"
      data:
        type: object
        required: [errors]
        properties:
          errors: { type: object }

    ledger_locked:
      kind: locked
      message: "The ledger is locked"
      data:
        type: object
        required: [locked_at]
        properties:
          locked_at: { type: string }

    ledger_unavailable:
      kind: unavailable
      message: "The ledger is unavailable. Try again shortly"

    ledger_unbalanced:
      kind: internal
      description: The ledger's debits and credits do not match. Never expected; someone needs to look.
      message: "Ledger integrity check failed"
```

```yaml
# config/servus/codes/payments.yml
codes:
  payments:
    card:
      refused:
        kind: payment_required
        message: "Card refused"
        data:
          type: object
          required: [reason]
          properties:
            reason: { type: string }
            decline_code: { type: string }

      expired:
        kind: payment_required
        message: "Card expired"
```

```yaml
# config/servus/codes/reports.yml
codes:
  reports:
    too_large:
      kind: too_large
      message: "A report covers at most 366 days"
```

## The codes

| Code | Kind (status) | Message | Data | Used on |
| --- | --- | --- | --- | --- |
| `account_frozen` | `legal_hold` (451) | This account is frozen by court order | none | [Code Catalog](/features/code-catalog), [Testing with Minitest](/testing/minitest), [What's New](/getting-started/whats-new) |
| `treasury.account_not_found` | `not_found` (404) | Account not found | none | [Call Chain](/core/call-chain), [Responses](/core/responses), [Error Handling](/features/error-handling), [Lazy Resolvers](/features/lazy-resolvers), [Testing Services](/testing/services), [Upgrading](/getting-started/upgrading), [Schema Validation](/features/schema-validation), [What's New](/getting-started/whats-new) |
| `treasury.account_closed` | `conflict` (409) | Account %{number} is closed | `number` (string, required) | [Guards](/features/guards), [Upgrading](/getting-started/upgrading), [What's New](/getting-started/whats-new) |
| `treasury.account_suspended` | `forbidden` (403) | Account %{number} is suspended | `number` (string, required) | [Guards](/features/guards), [Events](/features/event-bus), [Upgrading](/getting-started/upgrading) |
| `treasury.same_account` | `unprocessable` (422) | Cannot transfer to the same account | none | [Home](/), [Responses](/core/responses), [Error Handling](/features/error-handling), [Code Catalog](/features/code-catalog), [Guards](/features/guards), [Logging](/features/logging), [Testing Services](/testing/services), [Schema Validation](/features/schema-validation), [Service Objects](/core/service-objects) |
| `treasury.invalid_amount` | `unprocessable` (422) | The amount must be a whole number of gold dragons above zero | none | [Schema Validation](/features/schema-validation) |
| `treasury.insufficient_funds` | `unprocessable` (422) | Only %{available} gold dragons available | `available` (integer, required), `required` (integer) | [Call Chain](/core/call-chain), [Responses](/core/responses), [Error Handling](/features/error-handling), [Code Catalog](/features/code-catalog), [Guards](/features/guards), [Controllers](/rails/controllers), [Testing Services](/testing/services), [Testing Guards](/testing/guards), [Generators](/reference/generators), [Upgrading](/getting-started/upgrading), [Manifest](/reference/manifest), [Schema Validation](/features/schema-validation), [Testing with Minitest](/testing/minitest), [Logging](/features/logging), [What's New](/getting-started/whats-new), [RuboCop Plugin](/rails/rubocop) |
| `treasury.invalid_transfer` | `unprocessable` (422) | The transfer is invalid | `errors` (object, required) | [Error Handling](/features/error-handling) |
| `treasury.ledger_locked` | `locked` (423) | The ledger is locked | `locked_at` (string, required) | [Streaming](/features/streaming), [Upgrading](/getting-started/upgrading), [What's New](/getting-started/whats-new) |
| `treasury.ledger_unavailable` | `unavailable` (503) | The ledger is unavailable. Try again shortly | none | [Call Chain](/core/call-chain), [Error Handling](/features/error-handling), [Async Execution](/features/async-execution), [Logging](/features/logging), [Upgrading](/getting-started/upgrading), [Manifest](/reference/manifest), [Schema Validation](/features/schema-validation), [What's New](/getting-started/whats-new) |
| `treasury.ledger_unbalanced` | `internal` (500) | Ledger integrity check failed | none | [Responses](/core/responses), [Error Handling](/features/error-handling), [Upgrading](/getting-started/upgrading), [What's New](/getting-started/whats-new) |
| `payments.card.refused` | `payment_required` (402) | Card refused | `reason` (string, required), `decline_code` (string) | [Call Chain](/core/call-chain), [Responses](/core/responses), [Schema Validation](/features/schema-validation), [Controllers](/rails/controllers), [Upgrading](/getting-started/upgrading), [What's New](/getting-started/whats-new) |
| `payments.card.expired` | `payment_required` (402) | Card expired | none | [Composition](/core/composition), [Code Catalog](/features/code-catalog), [Call Chain](/core/call-chain), [Schema Validation](/features/schema-validation), [What's New](/getting-started/whats-new) |
| `reports.too_large` | `too_large` (413) | A report covers at most 366 days | none | [Streaming](/features/streaming), [What's New](/getting-started/whats-new) |

Examples also match the group `treasury`, on [Error Handling](/features/error-handling), [Testing Services](/testing/services), [Upgrading](/getting-started/upgrading) and [What's New](/getting-started/whats-new), and the group `payments.card`, on [Controllers](/rails/controllers).

`legal_hold` is the one kind the catalog adds. Every other kind is one Servus ships; see [Kinds](/features/code-catalog#kinds).

## Codes that are not in the catalog

A few examples name a code that is not here on purpose:

- `:insufficient_funds` and `:not_found` on [Code Catalog](/features/code-catalog#naming-a-code) show the `UnknownCodeError` a code without its group, or a kind, raises.
- `treasury.insufficent_funds`, misspelt, on [RuboCop Plugin](/rails/rubocop) and [What's New](/getting-started/whats-new) shows what `Servus/KnownCode` reports.
- `sufficient_balance` on [Generators](/reference/generators) is the placeholder `rails g servus:guard` writes, to be replaced with a code from your catalog.
- `insufficient_balance`, `must_be_present` and the other codes on [Upgrading](/getting-started/upgrading) are 1.x codes, shown as what you replace.
