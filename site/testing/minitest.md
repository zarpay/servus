# Testing with Minitest

Every RSpec matcher has a Minitest assertion that runs the same check. The response builders and stream helpers work the same in both.

## Setup

```ruby
# test/test_helper.rb
require 'servus/testing/minitest'

class ActiveSupport::TestCase
  include Servus::Testing::Minitest
end
```

`require 'servus/testing'` still loads the RSpec matchers, so RSpec suites don't change.

## The assertions

| RSpec | Minitest |
|---|---|
| `expect(result).to be_completed` | `assert_completed result` |
| `expect(result).to be_declined(:code, kind:).with_message(...).with_data(...)` | `assert_declined result, :code, kind:, message:, data:` |
| `expect { }.to emit_event(:e).with(...)` | `assert_emits_event(:e, payload:) { }` |
| `expect { }.to emit_event(:e).once` | `assert_emits_event(:e, count: 1) { }` |
| `expect { }.not_to emit_event(:e)` | `refute_emits_event(:e) { }` |
| `expect { }.to call_service(S).with(...)` | `assert_service_called(S, with:) { }` |
| `expect { }.to call_service(S).with(...).async` | `assert_service_called(S, with:, async: true) { }` |
| `expect { }.not_to call_service(S)` | `refute_service_called(S) { }` |
| `expect { }.to raise_service_error(:code, kind:)` | `assert_service_error(:code, kind:) { }` |
| `expect(S).to have_schema(:arguments)` | `assert_schema S, :arguments` |

## Examples

```ruby
class TransferGoldTest < ActiveSupport::TestCase
  include Servus::Testing::Minitest

  test "completes" do
    assert_completed Treasury::TransferGold::Service.call(from_account: vault, to_account: other, gold_dragons: 5)
  end

  test "declines when the vault is short" do
    result = Treasury::TransferGold::Service.call(from_account: vault, to_account: other, gold_dragons: 5_000)

    assert_declined result, :"treasury.insufficient_funds", data: { available: 100 }
  end

  test "emits the transfer" do
    event = assert_emits_event(:gold_transferred_event) do
      Treasury::TransferGold::Service.call(from_account: vault, to_account: other, gold_dragons: 5)
    end

    assert_equal 5, event.payload[:transferred]
    assert_equal "user:1", event.metadata.actor
  end

  test "schedules the raven" do
    assert_service_called(Ravens::Dispatch::Service, with: { house_id: 1 }, async: true) do
      post decrees_path, params: { message: "Winter" }
    end
  end

  test "an error! reaches the caller" do
    error = assert_service_error(:account_frozen) do
      Treasury::TransferGold::Service.call(from_account: frozen_vault, to_account: other, gold_dragons: 5)
    end

    assert_equal :legal_hold, error.reason.kind
  end
end
```

## Comparing values

RSpec's composable matchers, like `hash_including`, have no Minitest equivalent. So `data:`, `payload:` and `with:` compare with `==`.

For a looser check, use what the block assertions return:

| Assertion | Returns |
|---|---|
| `assert_emits_event` | the event: `name`, `payload` and `metadata`; the first one, with `count:` |
| `assert_service_called` | the matching call's arguments |
| `assert_service_error` | the raised `Servus::Error` |

```ruby
args = assert_service_called(Treasury::TransferGold::Service) { post transfers_path, params: }

assert_equal 5, args[:gold_dragons]
```

## How `assert_service_called` works

The same as `call_service`:
- **Without `async: true`**, the service runs, and the code under test gets its real response.
- **With `async: true`**, the call is recorded and no job is enqueued.

It needs no mocking library.
