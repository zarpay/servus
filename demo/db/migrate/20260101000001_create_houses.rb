# =============================================================================
# houses — the actor in every scenario
# =============================================================================
#
# A House is the owner of a Vault and the sender/recipient of Ravens. It exists
# mainly to give the `lazily` resolver something to resolve, and to give guards
# a record whose attributes they can inspect.
#
# `standing` drives LoyalHouseGuard, which passes only a loyal house, and
# Treasury::TransferGold, which refuses only a rebellious one:
#
#   LoyalHouseGuard.enforce!(house: house)
#
# so it deliberately has more than two values: a neutral house passes one
# check and fails the other.
class CreateHouses < ActiveRecord::Migration[8.1]
  def change
    create_table :houses do |t|
      t.string  :name,     null: false
      t.string  :sigil
      t.string  :standing, null: false, default: "loyal"
      t.boolean :attainted, null: false, default: false

      t.timestamps
    end

    add_index :houses, :name, unique: true
  end
end
