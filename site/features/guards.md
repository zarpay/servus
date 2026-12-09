# Guards

Guards are reusable precondition checks that halt service execution when a condition isn't met. Instead of scattering the same validation logic across many services, you give the check a name, an error contract, and a single place to maintain it.

## The problem guards solve

Without guards, preconditions accumulate as checks at the top of every service that needs them:

```ruby
def call
  failure(:"treasury.sender_closed")      unless @from_account.open?
  failure(:"treasury.receiver_closed")    unless @to_account.open?
  failure(:"treasury.sender_frozen")      if @from_account.frozen?
  failure(:"treasury.receiver_frozen")    if @to_account.frozen?
  failure(:"treasury.insufficient_funds") unless @from_account.balance >= @gold_dragons

  # finally, the actual business logic...
end
```

With a guard, all five checks collapse into one statement:

```ruby
def call
  enforce_eligible_transfer!(
    from: from_account,
    to: to_account,
    amount: @gold_dragons
  )

  from_account.withdraw!(@gold_dragons)
  to_account.deposit!(@gold_dragons)

  success(
    transferred: @gold_dragons,
    from_balance: from_account.balance,
    to_balance: to_account.balance
  )
end
```

The guard reads as a single precondition in domain language. When it fails, it ends the service with a failure `Response` with an error code, a kind, and a human-readable message — no manual wiring needed.

## Creating a guard

Generate the guard:

```bash
rails g servus:guard eligible_transfer

=> create app/guards/eligible_transfer_guard.rb
```

A guard inherits from `Servus::Guard` and defines its behavior with a small DSL:

| Method | Purpose |
| --- | --- |
| `test?` | **Required.** Zero-argument method that must return `true` (guard passes) or `false` (guard fails). Reads call arguments off the instance — they're stored as `@kwargs` and exposed as methods via `method_missing` |
| `error` | The full [catalog](/features/error-catalog) code the guard fails with, and a block that returns the error's data. Without it, the guard fails with `servus.guards.failed` |

A guard's message comes from the catalog, like every other failure's. The `error` block returns the error's **data**, which the catalog message interpolates with `%{name}` placeholders. The block is evaluated in the guard instance's context, where all kwargs are accessible directly as methods (e.g., `amount` instead of `kwargs[:amount]`).

```ruby
# app/guards/eligible_transfer_guard.rb
class EligibleTransferGuard < Servus::Guard
  error :"treasury.ineligible_transfer" do
    { reason: find_reason }
  end

  def test?
    from.open? &&
    to.open? &&
    !from.frozen? &&
    !to.frozen? &&
    from.balance >= amount
  end

  private

  def find_reason
    return "Sender account must be open" unless from.open?
    return "Receiver account must be open" unless to.open?
    return "Sender account is frozen" if from.frozen?
    return "Receiver account is frozen" if to.frozen?
    return "Insufficient funds: need #{amount}, have #{from.balance}" unless from.balance >= amount
  end
end
```

The code is declared in the error catalog, which gives the failure its kind:

```yaml
# config/servus/errors.yml
errors:
  treasury:
    ineligible_transfer:
      kind: unprocessable
      message: "Transfer ineligible: %{reason}"
      data:
        type: object
        required: [reason]
```

The guard names the full code wherever it is defined. Translations of the message go in your locale files under `servus.errors.treasury.ineligible_transfer`, as for [any code](/features/error-catalog#i18n).

This gives you a single, testable, and reusable guard that can be applied in any service that transfers gold — not just `Treasury::TransferGold`. The guard asserts itself the same way whether the service is called synchronously from an API request or asynchronously from a background job. Write the rule once, test it once, and enforce it everywhere.

## Built-in guards

Servus ships with four basic guards — `PresenceGuard`, `TruthyGuard`, `FalseyGuard`, and `StateGuard`. They're useful as reference implementations for how to build guards, but the real value of the guard system comes from domain-specific guards like `EligibleTransferGuard` above.

| Guard | Method | What it checks | Fails with |
| --- | --- | --- | --- |
| `PresenceGuard` | `enforce_presence!(user: user)` | Values are not nil or empty | `servus.guards.presence` |
| `TruthyGuard` | `enforce_truthy!(on: user, check: :active?)` | Attribute is truthy | `servus.guards.truthy` |
| `FalseyGuard` | `enforce_falsey!(on: user, check: :banned?)` | Attribute is falsey | `servus.guards.falsey` |
| `StateGuard` | `enforce_state!(on: order, check: :status, is: :open)` | Attribute matches a value | `servus.guards.state` |

All four are of kind `:unprocessable`. Their details are on `error.data` and their messages are in Servus's [built-in catalog](/features/error-catalog#built-in-codes). A service that calls `enforce_presence!(user: nil)` fails with:

```ruby
result.error.code     # => :"servus.guards.presence"
result.error.message  # => "user must be present (got nil)"
```

## Bang vs predicate

Each guard provides two methods:

```ruby
# Bang (!) — on failure, ends the service with a failure Response
enforce_eligible_transfer!(
  from: from_account,
  to: to_account,
  amount: @gold_dragons
)

# Predicate (?) — returns a boolean, execution continues
eligible = check_eligible_transfer?(
  from: from_account,
  to: to_account,
  amount: @gold_dragons
)

if eligible
  perform_standard_transfer
else
  perform_manual_review_transfer
end
```

Use bang methods for preconditions that must pass. Use predicate methods for conditional logic where both paths are valid.

## How guards fail

Guards use Ruby's `throw`/`catch` mechanism rather than `raise`/`rescue`. This is a deliberate choice — `throw`/`catch` is roughly 3-4x faster because `raise` has to generate a full stack trace on every exception. Ruby allocates the backtrace array, walks the call stack, and formats each frame into a string. For a precondition check that fires on every service call, that overhead adds up. `throw` skips all of it — it simply unwinds the stack to the nearest `catch` block with no backtrace generation.

When a bang guard fails, it throws a failure `Response`, the same way `failure` does. The framework catches this in the [call chain](/core/call-chain#_4-run-your-call-method) and the service ends with it:

```ruby
result = Treasury::TransferGold::Service.call(
  from_account: underfunded_account,
  to_account: night_watch_account,
  gold_dragons: 1000
)

result.success?        # => false
result.error.code      # => :"treasury.ineligible_transfer"
result.error.kind      # => :unprocessable
result.error.message   # => "Transfer ineligible: Insufficient funds: need 1000, have 50"
result.error.guard?    # => true
```

The caller never sees the guard mechanism — they get the same `Response` shape as any other failure. `error.guard?` tells a guard failure apart when that matters, for example in logs and [instrumentation](/features/instrumentation).

Guards can be used in any method of the service — `call` or private methods. The `throw` always unwinds to the `catch` block in the call chain regardless of how deep in the call stack the guard fires.

## Naming convention

Guard class names describe the **condition being checked**, not the action. The framework adds `enforce_` and `check_` prefixes automatically:

| Class name | Bang method | Predicate method |
| --- | --- | --- |
| `SufficientBalanceGuard` | `enforce_sufficient_balance!` | `check_sufficient_balance?` |
| `OpenAccountGuard` | `enforce_open_account!` | `check_open_account?` |
| `ActiveMembershipGuard` | `enforce_active_membership!` | `check_active_membership?` |

Don't use action verbs in the class name — `EnforceSufficientBalanceGuard` would generate `enforce_enforce_sufficient_balance!`.

## Configuration

```ruby
# config/initializers/servus.rb
Servus.configure do |config|
  config.include_default_guards = false  # disable built-in guards (default: true)
  config.guards_dir = 'app/guards'       # where custom guards live (default: 'app/guards')
end
```

Custom guards in `app/guards/` are automatically loaded by the Railtie. Files must follow the `*_guard.rb` naming convention.
