# Wrong answers at the code page since the password was last given, counted
# where the person answering cannot reset them.
#
# The first version kept this count in the Rails session. That is a cookie the
# browser hands back, and it can hand back the same one every time: keep the
# cookie the password step set, send it with each guess, and the count reads
# zero forever. A server-side count is the only kind a client cannot rewind.
class AddOtpFailedAttemptsToMembers < ActiveRecord::Migration[8.1]
  def change
    add_column :members, :otp_failed_attempts, :integer, default: 0, null: false
  end
end
