# frozen_string_literal: true

# Confirms bot accounts that existed before skip_confirmation_for_bots was added.
#
# Context: When Devise's :confirmable module was first enabled, bot accounts
# were created with confirmed_at: nil. This caused Devise's activatable Warden
# hook to reject sign_in attempts, breaking GraphQL/API access for any PAT
# linked to those bots.
#
# Fix: Backfill confirmed_at for all bot types (project_bot, group_bot,
# project_automation_bot). New bots will auto-confirm via the callback.
class BackfillConfirmedAtForBotAccounts < ActiveRecord::Migration[8.1]
  def up
    User.where(user_type: HasUserType::BOT_USER_TYPES, confirmed_at: nil).update_all(confirmed_at: Time.current)
  end

  def down
    raise ActiveRecord::IrreversibleMigration, 'Cannot determine which bot accounts were confirmed by this migration'
  end
end
