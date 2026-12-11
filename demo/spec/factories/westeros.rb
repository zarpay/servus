# frozen_string_literal: true

# =============================================================================
# Factories
# =============================================================================
#
# Deliberately plain. These factories exist only to give the specs realistic
# records to act on. Traits cover the states guards care about.
FactoryBot.define do
  factory :house do
    sequence(:name) { |n| "House #{n}" }
    sigil { "direwolf" }
    standing { "loyal" }
    attainted { false }

    # LoyalHouseGuard and Treasury::TransferGold reject this standing.
    trait :rebellious do
      standing { "rebellious" }
    end

    # Neither loyal nor rebellious: LoyalHouseGuard rejects it, and
    # Treasury::TransferGold lets it move gold.
    trait :neutral do
      standing { "neutral" }
    end

    # Citadel::RecordedSigilGuard rejects a house with no sigil.
    trait :unmarked do
      sigil { nil }
    end

    # Treasury::OpenVault and Treasury::TransferGold refuse a house in this
    # state, with treasury.house_attainted.
    trait :attainted do
      attainted { true }
    end

    trait :with_vault do
      after(:create) { |house| create(:vault, house: house) }
    end
  end

  factory :vault do
    house
    gold_dragons { 1_000 }
    sealed { false }

    # Ledger::UnsealedVaultGuard rejects a sealed vault, and
    # Treasury::TransferGold refuses it with treasury.vault_sealed.
    trait :sealed do
      sealed { true }
    end

    trait :empty do
      gold_dragons { 0 }
    end
  end

  factory :ledger_entry do
    vault
    amount { 50 }
    direction { "debit" }
    memo { "test entry" }
  end

  factory :raven do
    house
    message { "Winter is coming" }
    destination { "kings_landing" }
  end
end
