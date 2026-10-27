class CreateLocationKeys < ActiveRecord::Migration[8.1]
  def change
    create_table :location_keys do |t|
      t.references :member, null: false, foreign_key: true
      t.string :name, null: false
      # SHA-256 of the key. The key itself is shown once, when it is made, and
      # nobody ever needs it again: a second app gets a key of its own.
      t.string :token_digest, null: false
      t.datetime :last_used_at

      t.timestamps
    end

    add_index :location_keys, :token_digest, unique: true
  end
end
