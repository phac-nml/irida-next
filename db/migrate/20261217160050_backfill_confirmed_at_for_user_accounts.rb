# frozen_string_literal: true

# Confirms all existing user accounts after enabling Devise's :confirmable module.
#
# Context: When Devise's :confirmable module was first enabled, the confirmed_at
# column was added as NULL for all existing users. This causes Devise's
# active_for_authentication? check to reject unconfirmed users, locking out all
# pre-existing accounts.
#
# Fix: Backfill confirmed_at for all existing users. New users will receive a
# confirmation email. Bot accounts auto-confirm via the skip_confirmation_for_bots
# callback.
class BackfillConfirmedAtForUserAccounts < ActiveRecord::Migration[8.1]
  def up
    User.where(confirmed_at: nil).update_all(confirmed_at: Time.current)
  end

  def down
    raise ActiveRecord::IrreversibleMigration, 'Cannot determine which accounts were confirmed by this migration'
  end
end
