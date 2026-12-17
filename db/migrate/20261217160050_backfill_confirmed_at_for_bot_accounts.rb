# frozen_string_literal: true

# Backfills confirmed_at for bot accounts (project/group bots, automation bots) created while
# Devise's confirmable module was active but before User#skip_confirmation_for_bots existed.
# Those bots were persisted with confirmed_at nil, which made Devise's activatable Warden hook
# reject sign_in for them, breaking GraphQL/API access for any PAT belonging to such a bot.
class BackfillConfirmedAtForBotAccounts < ActiveRecord::Migration[8.1]
  def up
    User.where(user_type: HasUserType::BOT_USER_TYPES, confirmed_at: nil).update_all(confirmed_at: Time.current)
  end

  def down
    raise ActiveRecord::IrreversibleMigration, 'Cannot determine which bot accounts were confirmed by this migration'
  end
end
