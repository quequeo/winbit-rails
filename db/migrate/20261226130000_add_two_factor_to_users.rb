class AddTwoFactorToUsers < ActiveRecord::Migration[8.0]
  def change
    change_table :users, bulk: true do |t|
      t.text :otp_secret_ciphertext
      t.datetime :otp_enabled_at
      t.bigint :otp_last_used_timestamp
      t.jsonb :otp_backup_code_digests, null: false, default: []
      t.datetime :otp_backup_codes_generated_at
      t.integer :otp_failed_attempts, null: false, default: 0
      t.datetime :otp_locked_until
    end
  end
end
