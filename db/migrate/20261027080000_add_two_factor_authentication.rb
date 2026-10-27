# A second factor, for any member who wants one and for every member who uses
# the life log.
#
# Columns on `members` rather than rows in a table, because a member holds one
# authenticator and a second factor is not a way *in*: it is a condition on the
# one credential there already is. Passkeys are the opposite — several per
# member, each a credential of its own — and they get the `credentials` table
# in docs/phase-two.md when they land.
class AddTwoFactorAuthentication < ActiveRecord::Migration[8.1]
  def change
    change_table :members, bulk: true do |t|
      # Encrypted, through `encrypts :otp_secret`. This is the first column in
      # Kith that anything actually writes encrypted, so AR_ENCRYPTION_* stop
      # being optional the day somebody turns 2FA on — see CLAUDE.md,
      # *Deploying*.
      t.string :otp_secret
      # The whole of `Member#two_factor?`. No boolean beside it: two facts that
      # can disagree is how "enabled with no secret" happens.
      t.datetime :otp_enabled_at
      # The last step accepted, so the same code cannot be spent twice inside
      # the thirty seconds it is otherwise valid for.
      t.integer :otp_last_step
    end

    # Ten of them, made at setup and replaced wholesale. Stored as a SHA-256
    # digest: at eighty bits of entropy there is nothing for a password hash to
    # slow down, and these are not passwords anybody chose.
    create_table :recovery_codes do |t|
      t.references :member, null: false, foreign_key: true
      t.string :digest, null: false
      # Single-use. Spent rather than deleted, so "I have three left" is a
      # question the table can answer.
      t.datetime :used_at

      t.timestamps

      t.index [ :member_id, :digest ], unique: true
    end
  end
end
