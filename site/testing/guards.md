# Testing Guards

A guard is a plain class with two class methods, so its spec calls them directly. Test the guard on its own, both ways it can go, and test the services that enforce it as you test any decline.

## Testing a guard

`passes?` returns whether the guard passes. `enforce!` outside a service raises `Servus::Error`, which `raise_service_error` matches by code:

```ruby
# spec/guards/sufficient_balance_guard_spec.rb
RSpec.describe SufficientBalanceGuard do
  let(:account) { build(:account, balance: 100) }

  it "passes when the balance covers the amount" do
    expect(described_class.passes?(account: account, amount: 100)).to be true
  end

  it "declines when it does not" do
    expect(described_class.passes?(account: account, amount: 101)).to be false
  end

  it "declines with treasury.insufficient_funds" do
    expect { described_class.enforce!(account: account, amount: 101) }
      .to raise_service_error(:"treasury.insufficient_funds")
  end
end
```

To check the reason's data or message, take it from the raised `Servus::Error`:

```ruby
it "says how much is available" do
  expect { described_class.enforce!(account: account, amount: 101) }
    .to raise_error(Servus::Error) { |error|
      expect(error.reason.data.to_h).to eq(available: 100)
      expect(error.reason.message).to eq("Only 100 gold dragons available")
    }
end
```

A guard that declines with more than one code gets an example for each.

## Testing a service that enforces a guard

A guard's decline is an ordinary decline, so a service spec matches it with [`be_declined`](/testing/services#be-declined) like any other:

```ruby
describe "when the sender cannot cover the transfer" do
  let(:from_account) { create(:account, balance: 50) }

  it "declines with treasury.insufficient_funds" do
    expect(result).to be_declined(:"treasury.insufficient_funds").with_data(available: 50)
  end

  it "moves no gold" do
    expect { result }.not_to change { to_account.reload.balance }
  end
end
```

Test the rule itself in the guard's spec. The service's spec only needs one example per guard, to show the service enforces it.
