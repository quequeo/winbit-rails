# frozen_string_literal: true

# Todo el backoffice pide, además del ingreso (Google o clave), el código de la
# app autenticadora. La verificación queda en la sesión (cookie cifrada) atada
# al admin y a su activación vigente, y vence a las VERIFIED_FOR horas.
module AdminTwoFactorGate
  extend ActiveSupport::Concern

  SESSION_KEY = 'admin_two_factor'
  VERIFIED_FOR = 12.hours

  included do
    before_action :require_two_factor!
  end

  def self.clear(session)
    session.delete(SESSION_KEY)
  end

  private

  def two_factor_verified?
    data = session[SESSION_KEY]
    return false unless data.is_a?(Hash) && current_user&.two_factor_enabled?

    data['uid'] == current_user.id &&
      data['gen'] == current_user.two_factor_generation &&
      data['at'].to_i > VERIFIED_FOR.ago.to_i
  end

  def mark_two_factor_verified!
    session[SESSION_KEY] = {
      'uid' => current_user.id,
      'gen' => current_user.two_factor_generation,
      'at' => Time.current.to_i,
    }
  end

  def require_two_factor!
    return if two_factor_verified?

    setup_required = !current_user.two_factor_enabled?
    render json: {
      error: setup_required ? 'Activá la verificación en dos pasos para entrar al panel' : 'Ingresá el código de tu app autenticadora',
      code: 'two_factor_required',
      setupRequired: setup_required,
    }, status: :forbidden
  end
end
