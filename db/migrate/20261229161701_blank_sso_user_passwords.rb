# frozen_string_literal: true

# SSO (OmniAuth) users must not have a usable local password. Clears the generated or user-reset
# passwords and any outstanding reset tokens left over from before password login was blocked for them.
class BlankSsoUserPasswords < ActiveRecord::Migration[8.1]
  # Migration-local model so soft-deleted users are included and app validations/callbacks don't apply.
  class UserRecord < ActiveRecord::Base
    self.table_name = "users"
  end

  def up
    UserRecord.where.not(provider: [ nil, "" ])
              .where("encrypted_password <> '' OR reset_password_token IS NOT NULL")
              .update_all(encrypted_password: "", reset_password_token: nil, reset_password_sent_at: nil)
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Cleared SSO user passwords cannot be restored"
  end
end
