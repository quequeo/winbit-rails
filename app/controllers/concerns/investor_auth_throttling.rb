# frozen_string_literal: true

# Límite de intentos para el ingreso y el cambio de clave de inversores:
# - por IP: 5 por minuto en cada acción (rate_limit de Rails, usa Rails.cache);
# - por cuenta: 10 intentos fallidos por hora por email, contados en la tabla
#   investor_login_events (queda en la base, compartido entre dynos).
module InvestorAuthThrottling
  extend ActiveSupport::Concern

  IP_LIMIT = 5
  IP_WINDOW = 1.minute
  ACCOUNT_FAILURE_LIMIT = 10
  ACCOUNT_WINDOW = 1.hour
  TOO_MANY_ATTEMPTS_MESSAGE = 'Demasiados intentos. Probá de nuevo en unos minutos.'

  # rate_limit guarda el store al cargar la clase. Este objeto busca Rails.cache
  # en cada pedido, así el límite usa el store configurado en ese momento.
  module CurrentCacheStore
    def self.increment(...)
      Rails.cache.increment(...)
    end
  end

  THROTTLED_ACTIONS = %i[login google change_password password_reset password_reset_confirm].freeze

  included do
    THROTTLED_ACTIONS.each do |action|
      rate_limit to: IP_LIMIT,
                 within: IP_WINDOW,
                 only: action,
                 name: "investor-#{action}-ip",
                 store: CurrentCacheStore,
                 with: -> { render_too_many_attempts(retry_after: IP_WINDOW, reason: 'ip') }
    end
  end

  private

  # true si la cuenta superó el límite (y ya respondió 429).
  def account_attempts_exceeded?(email)
    return false if InvestorLoginEvent.recent_failures_for(email, within: ACCOUNT_WINDOW) < ACCOUNT_FAILURE_LIMIT

    render_too_many_attempts(retry_after: ACCOUNT_WINDOW, reason: 'account')
    true
  end

  def render_too_many_attempts(retry_after:, reason:)
    Rails.logger.warn("[investor-auth] rate limited (#{reason}) action=#{action_name} ip=#{request.remote_ip}")
    response.set_header('Retry-After', retry_after.to_i.to_s)
    render_error(TOO_MANY_ATTEMPTS_MESSAGE, status: :too_many_requests)
  end
end
