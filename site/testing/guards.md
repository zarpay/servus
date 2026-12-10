# Testing Guards

A guard is a plain class with two class methods, so its spec calls them directly. Test the guard on its own, both ways it can go, and test the services that enforce it as you test any failure.

## Testing a guard

`passes?` returns whether the guard passes. `enforce!` outside a service raises `Servus::Failure`, which `raise_service_failure` matches by code:

```ruby
# spec/guards/sufficient_balance_guard_spec.rb
RSpec.describe SufficientBalanceGuard do
  let(:account) { build(:account, balance: 100) }

  it "passes when the balance covers the amount" do
    expect(described_class.passes?(account: account, amount: 100)).to be true
  end

  it "fails when it does not" do
    expect(described_class.passes?(account: account, amount: 101)).to be false
  end

  it "fails with treasury.insufficient_funds" do
    expect { described_class.enforce!(account: account, amount: 101) }
      .to raise_service_failure(:"treasury.insufficient_funds")
  end
end
```

To check the failure's data or message, take the error from the raised `Servus::Failure`:

```ruby
it "says how much is available" do
  expect { described_class.enforce!(account: account, amount: 101) }
    .to raise_error(Servus::Failure) { |failure|
      expect(failure.error.data.to_h).to eq(available: 100)
      expect(failure.error.message).to eq("Only 100 gold dragons available")
    }
end
```

A guard that fails with more than one code gets an example for each.

## Testing a service that enforces a guard

A failed guard is an ordinary failure, so a service spec matches it with [`be_service_failure`](/testing/services#be-service-failure) like any other:

```ruby
describe "when the sender cannot cover the transfer" do
  let(:from_account) { create(:account, balance: 50) }

  it "fails with treasury.insufficient_funds" do
    expect(result).to be_service_failure(:"treasury.insufficient_funds").with_data(available: 50)
  end

  it "moves no gold" do
    expect { result }.not_to change { to_account.reload.balance }
  end
end
```

Test the rule itself in the guard's spec. The service's spec only needs one example per guard, to show the service enforces it.
