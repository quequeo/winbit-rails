# frozen_string_literal: true

# Pedidos a la API pública que llegan sin llave de sesión (versión vieja de la
# app), contados por día, acción y email. Cuando no queden pedidos de
# inversores reales, se puede prender PUBLIC_API_REQUIRE_TOKEN.
class LegacyPublicApiCall < ApplicationRecord
  def self.record!(endpoint:, email:, ip:, user_agent:)
    now = Time.current
    upsert(
      {
        id: SecureRandom.uuid,
        day: Date.current,
        endpoint: endpoint.to_s.truncate(100, omission: ''),
        email: email.to_s.strip.downcase.truncate(255, omission: ''),
        calls: 1,
        last_ip: ip,
        last_user_agent: user_agent.to_s.truncate(255, omission: '').presence,
        last_called_at: now,
        created_at: now,
        updated_at: now,
      },
      unique_by: :index_legacy_public_api_calls_unique_day,
      on_duplicate: Arel.sql(
        'calls = legacy_public_api_calls.calls + 1, last_ip = EXCLUDED.last_ip, ' \
        'last_user_agent = EXCLUDED.last_user_agent, last_called_at = EXCLUDED.last_called_at, ' \
        'updated_at = EXCLUDED.updated_at'
      )
    )
  end

  # Resumen para el admin: pedidos sin llave de los últimos días.
  def self.summary(days: 7)
    scope = where(day: (days - 1).days.ago.to_date..)
    {
      days: days,
      totalCalls: scope.sum(:calls),
      emails: scope.where.not(email: '').distinct.count(:email),
      lastCalledAt: scope.maximum(:last_called_at)&.iso8601,
    }
  end
end
