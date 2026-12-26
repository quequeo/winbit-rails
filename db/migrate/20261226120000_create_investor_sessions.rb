# frozen_string_literal: true

# Sesiones de la app del inversor: cada celular (navegador) que inicia sesión
# recibe una llave propia (token). Acá se guarda solo su huella (SHA-256), nunca
# la llave en claro. Vence a los 30 días sin uso y se puede cerrar desde el admin.
# unlocked_until queda para el desbloqueo con PIN (paso c).
class CreateInvestorSessions < ActiveRecord::Migration[8.0]
  def change
    create_table :investor_sessions, id: :string do |t|
      t.string :investor_id, null: false
      t.string :token_digest, null: false
      t.string :auth_method, null: false
      t.string :ip
      t.string :user_agent
      t.datetime :last_used_at, null: false
      t.datetime :expires_at, null: false
      t.datetime :revoked_at
      t.string :revoked_reason
      t.datetime :unlocked_until
      t.timestamps
    end

    add_index :investor_sessions, :token_digest, unique: true
    add_index :investor_sessions, %i[investor_id revoked_at]
    add_foreign_key :investor_sessions, :investors, on_delete: :cascade

    # Pedidos a la API pública que llegan sin llave (app vieja), uno por día,
    # inversor y acción, para saber cuándo se puede cerrar la puerta vieja.
    create_table :legacy_public_api_calls, id: :string do |t|
      t.date :day, null: false
      t.string :endpoint, null: false
      t.string :email, null: false, default: ''
      t.integer :calls, null: false, default: 0
      t.string :last_ip
      t.string :last_user_agent
      t.datetime :last_called_at, null: false
      t.timestamps
    end

    add_index :legacy_public_api_calls, %i[day endpoint email], unique: true,
                                                                 name: 'index_legacy_public_api_calls_unique_day'
  end
end
