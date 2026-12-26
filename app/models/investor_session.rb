# frozen_string_literal: true

# La sesión de un celular (navegador) del inversor en la app. El celular guarda
# la llave en claro; el servidor, solo su SHA-256. La sesión dura 30 días desde
# el último uso y se puede cerrar (revocar) sola, por cambio de clave o desde el admin.
class InvestorSession < ApplicationRecord
  AUTH_METHODS = %w[own_password shared_password google].freeze
  REVOKE_REASONS = %w[logout password_changed password_reset admin].freeze
  TTL = 30.days
  # No se reescribe la fila en cada pedido: alcanza con renovar una vez por hora.
  TOUCH_EVERY = 1.hour

  belongs_to :investor

  validates :token_digest, presence: true, uniqueness: true
  validates :auth_method, inclusion: { in: AUTH_METHODS }
  validates :revoked_reason, inclusion: { in: REVOKE_REASONS }, allow_nil: true
  validates :last_used_at, :expires_at, presence: true

  scope :active, -> { where(revoked_at: nil).where('expires_at > ?', Time.current) }

  class << self
    # Crea la sesión y devuelve [sesión, llave en claro]. La llave solo se ve acá.
    def issue!(investor:, auth_method:, ip: nil, user_agent: nil)
      token = SecureRandom.urlsafe_base64(32)
      now = Time.current
      session = create!(
        investor: investor,
        token_digest: digest(token),
        auth_method: auth_method,
        ip: ip,
        user_agent: user_agent.to_s.truncate(255, omission: '').presence,
        last_used_at: now,
        expires_at: now + TTL
      )
      [ session, token ]
    end

    # La sesión vigente de esa llave, o nil si no existe, venció o se cerró.
    def find_by_token(token)
      return nil if token.blank?

      active.includes(:investor).find_by(token_digest: digest(token))
    end

    def digest(token)
      Digest::SHA256.hexdigest(token.to_s)
    end

    # Cierra todas las sesiones abiertas del inversor (salvo una, si se indica).
    # Devuelve cuántas cerró.
    def revoke_all_for!(investor, reason:, except: nil)
      scope = where(investor_id: investor.id, revoked_at: nil)
      scope = scope.where.not(id: except.id) if except
      scope.update_all(revoked_at: Time.current, revoked_reason: reason, updated_at: Time.current)
    end
  end

  def revoke!(reason:)
    update!(revoked_at: Time.current, revoked_reason: reason) if revoked_at.nil?
  end

  # Vencimiento deslizante: cada uso corre el vencimiento 30 días.
  def touch_usage!(ip: nil)
    now = Time.current
    return if last_used_at > now - TOUCH_EVERY

    update_columns(last_used_at: now, expires_at: now + TTL, ip: ip || self.ip, updated_at: now)
  end

  def expires_at_iso
    expires_at.iso8601
  end
end
