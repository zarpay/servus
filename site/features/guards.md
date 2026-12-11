# Guards

A guard is a rule that several services share, written once as a small class. It says whether something holds, and declines with a code from the [code catalog](/features/code-catalog) when it does not. A service calls it by name:

```ruby
def call
  OpenAccountGuard.enforce!(account: from_account)
  SufficientBalanceGuard.enforce!(account: from_account, amount: gold_dragons)

  from_account.withdraw!(gold_dragons)
  to_account.deposit!(gold_dragons)

  complete(from_balance: from_account.balance, to_balance: to_account.balance)
end
```

`enforce!` ends the service with the guard's decline when the rule does not hold. The service needs no `if` and no `return`.

## Writing a guard

A guard inherits from `Servus::Guard`, declares its arguments in an `arguments` schema, as a [service](/core/service-objects#arguments) does, and implements `verify`. `verify` returns when the guard passes, and calls `decline` when it does not:

```ruby
# app/guards/sufficient_balance_guard.rb
class SufficientBalanceGuard < Servus::Guard
  schema arguments: {
    type: "object",
    required: ["account", "amount"],
    properties: {
      account: { type: "object" },
      amount: { type: "integer" }
    }
  }

  def verify
    return if account.balance >= amount

    decline(:"treasury.insufficient_funds", data: { available: account.balance })
  end
end
```

`decline` takes what a service's [`decline`](/features/error-handling) takes: the full code of a catalog entry, and optionally `data:` and `message:`. The entry gives the reason its kind and message, and its data schema checks the data:

```yaml
# config/servus/errors.yml
errors:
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

Translations of the message go in your locale files under `servus.errors.treasury.insufficient_funds`, as for [any code](/features/code-catalog#i18n). A code that is not in the catalog raises `Servus::Codes::UnknownCodeError` when the guard declines.

The data is checked when a service, or a service's stream, ends with the guard's decline, as it checks its own: data that breaks the schema raises `Servus::InvalidResultError`. `enforce!` outside a service and `passes?` do not check it.

`decline` ends `verify` wherever it is called, so `verify` can hand the work to private methods, and one guard can decline with more than one code:

```ruby
class OpenAccountGuard < Servus::Guard
  schema arguments: {
    type: "object",
    required: ["account"],
    properties: {
      account: { type: "object" }
    }
  }

  def verify
    decline(:"treasury.account_closed", data: { number: account.number }) if account.closed?
    decline(:"treasury.account_suspended", data: { number: account.number }) if account.suspended?
  end
end
```

`decline` is private to the guard. Callers use the class methods.

## Arguments

A guard's arguments follow the same rules as a [service's](/core/service-objects#arguments):

- Each property in the schema's top-level `properties` becomes an instance variable and a private reader, set to the value passed, else the property's `default`, else `nil`.
- An argument the schema does not list raises `ArgumentError`. A guard without an `arguments` schema takes no arguments.
- A guard does not write `initialize`. One that does, or gets one from a module such as Dry::Initializer, raises `Servus::InitializerDefinedError` the first time it runs.
- A property must be a valid Ruby name, and must not replace a public `Object` method such as `hash` or `class`.

`enforce!` and `passes?` check the arguments against the schema before the guard runs. Arguments that break it raise `Servus::InvalidArgumentsError`, from both methods: a wrong argument is a bug in the caller, not an answer of `false`.

```ruby
SufficientBalanceGuard.passes?(account: from_account, amount: "fifty")
# => raises Servus::InvalidArgumentsError: Invalid arguments for SufficientBalanceGuard: value at `/amount` is not an integer
```

`Guard.new` is private. A guard runs only through `enforce!` and `passes?`, so its arguments are always checked.

## `enforce!` and `passes?`

Every guard has two class methods, which take the guard's arguments as keywords:

| Method | When the guard passes | When it does not |
| --- | --- | --- |
| `enforce!` | Returns `nil` | Ends the running service with the guard's decline |
| `passes?` | Returns `true` | Returns `false`, and ends nothing |

`passes?` runs the same `verify`, for a question where both answers are fine:

```ruby
def call
  if SufficientBalanceGuard.passes?(account: from_account, amount: gold_dragons)
    transfer_now
  else
    queue_for_review
  end
end
```

An argument the guard's schema does not list raises `ArgumentError`. A missing required argument, or one of the wrong type, raises `Servus::InvalidArgumentsError` (see [Arguments](#arguments)).

### Where `enforce!` can be called

`enforce!` ends the service wherever the service is when it is called:

- in `call`
- in a private method of the service, or in any code `call` reaches
- inside a [`stream`](/features/streaming) block, where it ends the stream with the decline
- inside a [`rescue_from`](/features/error-handling#rescue-from-—-declarative-exception-handling) block, where the decline becomes the service's response

```ruby
def call
  vouch_for_balance! if opening_balance.positive?

  account = Account.create!(owner: owner, balance: opening_balance)
  complete(account_id: account.id)
end

private

# Nothing checks what this returns: a guard that declines ends the service from here.
def vouch_for_balance!
  SufficientBalanceGuard.enforce!(account: sponsor_account, amount: opening_balance)
end
```

Outside a service there is nothing to end, so `enforce!` raises `Servus::Error` instead, as [`error!`](/features/error-handling) does. In a controller, that is a decline like any other: an action that does not rescue it answers with the status of the reason's kind, and a `rescue_from Servus::Error` in a base controller renders it as it renders every [unhandled decline](/rails/controllers):

```ruby
class WithdrawalsController < ApplicationController
  def create
    account = current_user.accounts.find(params[:account_id])
    SufficientBalanceGuard.enforce!(account: account, amount: params[:amount].to_i)

    # ...
  end
end
```

### One guard, one rule

A guard never calls another guard. Each guard is one rule with its own decline, and the service is where rules are combined: it enforces each guard it needs, in order. A rule that needs another guard's answer belongs in the service, not inside `verify`.

## A guard or a `decline`?

A check that only one service makes is clearer as a `decline` in that service, where the reader sees the rule and its code together:

```ruby
decline(:"treasury.same_account") if from_account == to_account
```

A guard is for a rule several services share. Its name says what must hold, and the rule, its code and its data are written once, so every service that enforces it declines the same way. Name a guard after the condition it checks, not after an action: `SufficientBalanceGuard`, `OpenAccountGuard`, `ActiveMembershipGuard`.

A guard is named where it is used, so `grep SufficientBalanceGuard` finds every service that enforces it, and two guards with the same name in different modules, such as `Ledger::UnsealedVaultGuard` and `Citadel::UnsealedVaultGuard`, never collide.

## A guard's decline is an ordinary decline

The service's caller gets the same `Response` it gets from `decline`:

```ruby
result = Treasury::TransferGold::Service.call(
  from_account: underfunded_account,
  to_account: night_watch_account,
  gold_dragons: 1000
)

result.completed?      # => false
result.reason.code     # => :"treasury.insufficient_funds"
result.reason.kind     # => :unprocessable
result.reason.message  # => "Only 50 gold dragons available"
result.reason.data     # => { available: 50 }
```

A service that lists its codes in a [decline schema](/features/schema-validation#decline-schemas) lists the codes of the guards it enforces too: a guard's decline is checked against the service's schema as any decline is, and a code the schema does not list raises `Servus::InvalidResultError`.

Everything downstream treats it the same way too: it is [logged](/features/logging) as a `declined` line, its [`call.servus`](/features/instrumentation) outcome is `:decline`, the service's `on: :decline` [events](/features/event-bus) fire, a controller's `on.decline(:"treasury.insufficient_funds")` handles it, and specs match it with `be_declined(:"treasury.insufficient_funds")`.

## How it works

`enforce!` and `decline` use Ruby's `throw`, not `raise`. A decline ends the service by unwinding to the `catch` in the [call chain](/core/call-chain#_4-run-your-call-method), however deep in the stack it was thrown, without building a backtrace. `rescue` does not see it and `ensure` runs; leaving an ActiveRecord `transaction` or `with_lock` block this way commits the transaction.

## Where guards live

Guards live in `app/guards` by convention. They are named where they are used, so Rails autoloads them like any other class: no file needs requiring, and a guard can live anywhere the autoloader looks.

[`rails g servus:guard`](/rails/generators#servus-guard) writes a guard and its spec, to `config.guards_dir` (default `app/guards`):

```bash
rails g servus:guard sufficient_balance

=> create app/guards/sufficient_balance_guard.rb
=> create spec/guards/sufficient_balance_guard_spec.rb
```

See [Testing Guards](/testing/guards) for the spec.
