# frozen_string_literal: true

# Registro de cada intento de ingreso o de cambio de clave de los inversores:
# con qué clave entró (propia o compartida), si salió bien, desde qué IP y
# navegador. Nunca se guarda la clave. Sirve para saber quién sigue usando la
# clave compartida antes de retirarla y para el límite de intentos por cuenta.
class CreateInvestorLoginEvents < ActiveRecord::Migration[8.0]
  def change
    create_table :investor_login_events, id: :string do |t|
      t.string :investor_id
      t.string :email, null: false
      t.string :action, null: false
      t.string :auth_method
      t.boolean :success, null: false, default: false
      t.string :failure_reason
      t.string :ip
      t.string :user_agent
      t.datetime :created_at, null: false
    end

    add_index :investor_login_events, %i[email created_at]
    add_index :investor_login_events, %i[investor_id created_at]
    add_foreign_key :investor_login_events, :investors, on_delete: :nullify
  end
end
