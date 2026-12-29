# frozen_string_literal: true

# Adds the columns required by Devise's confirmable module (email confirmation and,
# via unconfirmed_email, reconfirmation on email change) to users.
class AddConfirmableToUsers < ActiveRecord::Migration[8.1]
  def change
    ## Confirmable
    add_column :users, :confirmation_token, :string
    add_column :users, :confirmed_at, :datetime
    add_column :users, :confirmation_sent_at, :datetime
    add_column :users, :unconfirmed_email, :string # Only if using reconfirmable

    add_index :users, :confirmation_token, unique: true
  end
end
