# Code Catalog

The code catalog is a set of YAML files that lists every way your services can decline: the code, the kind of reason it is, and the message a person reads. Services name a code; the catalog supplies the rest. Every decline a service can produce has an entry, and so does every code `error!` raises with.

The examples in these docs use the codes in the [Example Code Catalog](/reference/example-catalog).

```yaml
# config/servus/codes/codes.yml
codes:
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
          required: { type: integer }
```

```ruby
decline(:"treasury.insufficient_funds", data: { available: 10 })

result.reason.code    # => :"treasury.insufficient_funds"
result.reason.kind    # => :unprocessable
result.reason.message # => "Only 10 gold dragons available"
```

Servus reads every `.yml` file under `config/servus/codes/`: at boot in Rails, and otherwise the first time the catalog is needed, such as when the first reason is built. `rails g servus:install` writes a starter file, `config/servus/codes/codes.yml`. A decline names the full code of an entry, so add an entry before the first `decline` that uses it.

## Entries and groups

Under `codes:`, a hash with a `kind` key is an **entry**. Any other hash is a **group**. An entry's code is the dotted path to it, so the catalog can be flat, nested, or both:

```yaml
codes:
  account_frozen:           # code: account_frozen
    kind: legal_hold        # a kind the catalog adds, see Kinds below
    description: A court order has frozen the account. Nothing moves in or out until it is lifted.
    message: "This account is frozen by court order"

  treasury:
    same_account:           # code: treasury.same_account
      kind: unprocessable
      message: "Cannot transfer to the same account"

  payments:
    card:
      expired:              # code: payments.card.expired
        kind: payment_required
        message: "Card expired"
```

An entry is a leaf: it cannot hold other entries. An entry has only the four keys below.

### Entry keys

| Key | Required | What it is |
| --- | --- | --- |
| `kind` | Yes | One of the [kinds](#kinds). Decides how callers and the Rails layer treat the decline. |
| `message` | No | What a person reads: one string, in the default language. |
| `description` | No | A note for the team: when this code is used and what it means. |
| `data` | No | A JSON Schema the decline's `data:` must match. |

## Kinds

A kind is the broad category of a reason. Servus ships these, each with the HTTP status the Rails layer answers with:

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

codes:
  account_frozen:
    kind: legal_hold
    description: A court order has frozen the account. Nothing moves in or out until it is lifted.
    message: "This account is frozen by court order"
```

Giving a kind Servus ships a status, such as `rate_limited: 420`, changes the status of every entry of that kind.

An entry whose kind is not defined stops the catalog from loading.

## Naming a code

A service, a guard and `rescue_from` name an entry by its full code, the whole dotted path, from anywhere:

```ruby
decline(:"payments.card.expired")
```

The catalog is always strict. A code that is not in it raises `Servus::Codes::UnknownCodeError`, with the full code when one ends the same way. Here `:insufficient_funds` is missing its group, so it is not a code:

```
:insufficient_funds is not a code in the code catalog. Did you mean :"treasury.insufficient_funds"?
```

A kind in the code's place, such as `:not_found`, raises the same error and says it is a kind:

```
:not_found is not a code in the code catalog. It is a kind: name a catalog code whose kind is :not_found, or match it with kind:.
```

[`reason.matches?`](/features/error-handling#the-reason), `on.decline` in a controller and the RSpec matchers take a full code or a group, and check it against the catalog the same way.

## Messages

A message is one string, written in the default language. Translations go in your [locale files](#i18n). A message that is not a String, such as one string per locale, stops the catalog from loading with `Servus::Codes::InvalidCatalogError`.

`%{name}` is filled from the decline's `data:`. Building the message of a decline that did not carry the data its template names raises `I18n::MissingInterpolationArgument`, and a call builds it when it logs the outcome. Declare that data as required in the entry's [data schema](#data-schema), so such a decline raises `Servus::InvalidResultError` from its data schema instead.

### I18n

Translations live in your locale files, under `servus.codes.<code>`:

```yaml
# config/locales/es.yml
es:
  servus:
    codes:
      treasury:
        insufficient_funds: "Solo hay %{available} dragones de oro"
```

### Precedence

The message is resolved when `reason.message` is read. The first of these that exists is used:

1. `message:` passed to `decline` or `error!`
2. The I18n key `servus.codes.<code>`
3. The catalog entry's `message`
4. The kind in words, such as `"Not found"`

The `description` is never used as a message: it is written for your team, not your clients.

## Data schema

An entry's `data` is a JSON Schema. When a service declines with that code, the decline's data is validated against it, the same way a [result schema](/features/schema-validation) is:

```ruby
decline(:"treasury.insufficient_funds", data: { available: "ten" })
# => raises Servus::InvalidResultError:
#    Invalid data for decline treasury.insufficient_funds from Treasury::TransferGold::Service:
#    value at `/available` is not an integer
```

Clients can then rely on the shape of a reason's data as they rely on a result's. A service's own [`decline:` schema](/features/schema-validation#decline-schemas), if it declares one, is checked as well, against the reason's code, kind and data.

## Where the catalog lives

By default, every `.yml` file under `config/servus/codes/` (`config/servus/codes/**/*.yml`), relative to the application root. Repoint it with `config.codes_path`, which takes a path or a glob:

```ruby
# config/initializers/servus.rb
Servus.configure do |config|
  config.codes_path = "config/catalog/*.yml"
end
```

With a glob, every matching file is read into one catalog. Each file may hold `kinds:` and `codes:`. Two files that declare the same code stop the catalog from loading. When two files give one kind a status, the later file wins.

A path or glob that matches no file is not an error. The catalog has no codes, and every `decline` then raises `Servus::Codes::UnknownCodeError`.

Outside Rails, relative paths are taken from `config.root`, which defaults to the working directory.

## Validation

The catalog does not load when:

- two entries have the same code, which raises `Servus::Codes::DuplicateCodeError`
- an entry's kind is not defined, which raises `Servus::Codes::UnknownKindError`
- an entry is malformed: it has no `kind` (or a misspelled one), it is empty, its `kind` is not a name, it has a key other than `kind`, `message`, `description` and `data`, or its `message` is not a String. Each raises `Servus::Codes::InvalidCatalogError`.

All of these are `Servus::Codes::InvalidCatalogError`s and name the file, by its full path, and the entry, for example:

```
/app/config/servus/codes/treasury.yml: treasury.insufficient_funds has status:, which an entry does not take. An entry takes kind:, message:, description:, data:.
```

## Reloading

In Rails the catalog is loaded at boot, so a broken file fails fast. In development it is read again when a catalog file changes, with the rest of your code. A new file added to a glob is picked up on the next restart.

Elsewhere, call `Servus::Codes.reload!` to read it again.
