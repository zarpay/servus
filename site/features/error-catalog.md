# Error Catalog

The error catalog is one YAML file that lists every way your services can fail: the code, the kind of failure it is, and the message a person reads. Services name a code; the catalog supplies the rest.

```yaml
# config/servus/errors.yml
errors:
  account_frozen:
    kind: conflict
    message: "This account is frozen"

  treasury:
    insufficient_funds:
      kind: unprocessable
      description: The source account cannot cover the transfer.
      message: "Only %{available} gold dragons available"
      data:
        type: object
        required: [available]
        properties:
          available: { type: integer }
```

```ruby
failure(:insufficient_funds, data: { available: 10 })

result.error.code     # => :"treasury.insufficient_funds"
result.error.kind     # => :unprocessable
result.error.message  # => "Only 10 gold dragons available"
```

Servus reads `config/servus/errors.yml`: at boot in Rails, and otherwise when the first failure is built. `rails g servus:install` writes a starter file. An application with no catalog file still works: failures name a [kind](/features/error-handling#failure-without-a-code) instead of a code.

## Entries and groups

Under `errors:`, a hash with a `kind` key is an **entry**. Any other hash is a **group**. An entry's code is the dotted path to it, so the catalog can be flat, nested, or both:

```yaml
errors:
  account_frozen:           # code: account_frozen
    kind: conflict

  payments:
    card:
      declined:             # code: payments.card.declined
        kind: payment_required
      expired:              # code: payments.card.expired
        kind: payment_required
```

An entry is a leaf: it cannot hold other entries.

### Entry keys

| Key | Required | What it is |
| --- | --- | --- |
| `kind` | Yes | One of the [kinds](#kinds). Decides how callers and the Rails layer treat the failure. |
| `message` | No | What a person reads. A string, or one string per locale. |
| `description` | No | A note for the team: when this error happens and what it means. |
| `data` | No | A JSON Schema the failure's `data:` must match. |

## Kinds

A kind is the broad category of a failure. Servus ships these, each with the HTTP status the Rails layer answers with:

| Kind | Status |
| --- | --- |
| `bad_request` | 400 |
| `unauthorized` | 401 |
| `payment_required` | 402 |
| `forbidden` | 403 |
| `not_found` | 404 |
| `not_acceptable` | 406 |
| `timeout` | 408 |
| `conflict` | 409 |
| `gone` | 410 |
| `precondition_failed` | 412 |
| `too_large` | 413 |
| `unsupported` | 415 |
| `invalid` | 422 |
| `unprocessable` | 422 |
| `locked` | 423 |
| `rate_limited` | 429 |
| `internal` | 500 |
| `not_implemented` | 501 |
| `bad_gateway` | 502 |
| `unavailable` | 503 |
| `gateway_timeout` | 504 |

The top-level `kinds:` section adds a kind or changes a default's status:

```yaml
kinds:
  legal_hold: 451
  rate_limited: 420

errors:
  account_frozen:
    kind: legal_hold
```

An entry whose kind is not defined stops the catalog from loading.

## Short codes

Inside a service, a code is looked up from the service's namespace outwards, the way Ruby looks up a constant. The namespace is the service's enclosing modules:

```ruby
module Treasury
  module Transfers
    module Create
      class Service < Servus::Base
        def call
          failure(:insufficient_funds)
          # tries treasury.transfers.create.insufficient_funds
          #       treasury.transfers.insufficient_funds
          #       treasury.insufficient_funds
          #       insufficient_funds
        end
      end
    end
  end
end
```

The first match wins. A full code is found from anywhere, and a dotted code can be relative too:

```ruby
failure(:"payments.card.declined")  # from any service
failure(:"card.declined")           # from a service under Payments
```

Guards and `rescue_from` resolve short codes the same way, from the guard's or the service's namespace.

A code that matches nothing raises `Servus::Errors::UnknownCodeError`:

```
:insufficent_funds is not a code in the error catalog, nor a kind. Did you mean :"treasury.insufficient_funds"?
```

## Messages

A message can be one string, or one per locale:

```yaml
errors:
  treasury:
    insufficient_funds:
      kind: unprocessable
      message:
        en: "Only %{available} gold dragons available"
        es: "Solo hay %{available} dragones de oro"
```

A per-locale message uses the current `I18n.locale`, then the default locale, then the first one listed.

`%{name}` is filled from the failure's `data:`. Reading the message of a failure that did not carry the data its template names raises `I18n::MissingInterpolationArgument`, so declare that data as required in the entry's [data schema](#data-schema).

### I18n

Messages can live in your locale files instead, under `servus.errors.<code>`:

```yaml
# config/locales/en.yml
en:
  servus:
    errors:
      treasury:
        insufficient_funds: "Only %{available} gold dragons available"
```

### Precedence

The message is resolved when `error.message` is read. The first of these that exists is used:

1. `message:` passed to `failure`
2. The I18n key `servus.errors.<code>`
3. The catalog entry's `message`
4. The kind in words, such as `"Not found"`

The `description` is never used as a message: it is written for your team, not your clients.

## Data schema

An entry's `data` is a JSON Schema. When a service fails with that code, the failure's data is validated against it, the same way a [result schema](/features/schema-validation) is:

```ruby
failure(:insufficient_funds, data: { available: "ten" })
# => raises Servus::InvalidResultError:
#    Invalid data for error treasury.insufficient_funds from Treasury::TransferGold::Service:
#    value at `/available` is not an integer
```

Clients can then rely on the shape of an error's data as they rely on a result's. A service's own `failure:` schema, if it declares one, is checked as well.

## Where the catalog lives

By default, `config/servus/errors.yml`, relative to the application root. Repoint it with `config.errors_path`, which takes a path or a glob:

```ruby
# config/initializers/servus.rb
Servus.configure do |config|
  config.errors_path = "config/servus/errors/**/*.yml"
end
```

With a glob, every matching file is read into one catalog. Each file may hold `kinds:` and `errors:`. Two files that declare the same code stop the catalog from loading. When two files give one kind a status, the later file wins.

Outside Rails, relative paths are taken from `config.root`, which defaults to the working directory.

## Strict mode

By default the catalog is open: a failure may name a kind instead of a code.

```ruby
failure(kind: :conflict, message: "Account is closed")
```

Strict mode refuses those, so every failure a service can produce is in the catalog:

```ruby
Servus.configure do |config|
  config.error_catalog = :strict
end
```

```ruby
failure(kind: :conflict, message: "Account is closed")
# => raises Servus::Errors::UncataloguedError
```

This covers guards and `rescue_from` too. A guard that declares no `error` code fails with the kind `:unprocessable`, which a strict catalog refuses.

## Built-in codes

Servus's own guards fail with codes under the `servus` group:

| Code | Kind |
| --- | --- |
| `servus.guards.presence` | `unprocessable` |
| `servus.guards.truthy` | `unprocessable` |
| `servus.guards.falsey` | `unprocessable` |
| `servus.guards.state` | `unprocessable` |

Leave the `servus` group to Servus.

## Validation

The catalog does not load when:

- two entries have the same code, which raises `Servus::Errors::DuplicateCodeError`
- an entry's kind is not defined, which raises `Servus::Errors::UnknownKindError`

Both are `Servus::Errors::InvalidCatalogError`s and name the file and the entry. Beyond that the catalog is taken as written.

## Reloading

In Rails the catalog is loaded at boot, so a broken file fails fast. In development it is read again when a catalog file changes, with the rest of your code. A new file added to a glob is picked up on the next restart.

Elsewhere, call `Servus::Errors.reload!` to read it again.
