# frozen_string_literal: true

# Verificación en dos pasos de los admins: un código de 6 números de una app
# autenticadora (TOTP, tipo Google Authenticator) y códigos de respaldo de un
# solo uso. La base no guarda nada en claro: el secreto va cifrado con una clave
# derivada de secret_key_base y los códigos de respaldo solo como HMAC. Si se
# rota secret_key_base, cada admin tiene que volver a activar la verificación.
module UserTwoFactor
  extend ActiveSupport::Concern

  OTP_ISSUER = 'Winbit Admin'
  OTP_DRIFT_SECONDS = 30
  BACKUP_CODES_COUNT = 10
  BACKUP_CODE_ALPHABET = 'abcdefghjkmnpqrstuvwxyz23456789'.chars.freeze
  MAX_FAILED_ATTEMPTS = 5
  LOCK_DURATION = 15.minutes

  class AlreadyEnabled < StandardError; end

  class_methods do
    def otp_encryptor
      key = Rails.application.key_generator.generate_key('winbit-admin-two-factor-secret', 32)
      ActiveSupport::MessageEncryptor.new(key)
    end

    def backup_code_digest(code)
      key = Rails.application.key_generator.generate_key('winbit-admin-two-factor-backup-codes', 32)
      OpenSSL::HMAC.hexdigest('SHA256', key, normalize_backup_code(code))
    end

    def normalize_backup_code(code)
      code.to_s.downcase.gsub(/[^a-z0-9]/, '')
    end
  end

  def two_factor_enabled?
    otp_enabled_at.present? && otp_secret_ciphertext.present?
  end

  def two_factor_locked?
    otp_locked_until.present? && otp_locked_until.future?
  end

  # Identifica la activación vigente: si un Super Admin la reinicia, las
  # verificaciones hechas antes en el navegador dejan de valer.
  def two_factor_generation
    otp_enabled_at.present? ? (otp_enabled_at.to_f * 1000).to_i : 0
  end

  def backup_codes_remaining
    Array(otp_backup_code_digests).size
  end

  # Genera un secreto nuevo (todavía sin activar) y lo devuelve en claro para el QR.
  def begin_two_factor_setup!
    raise AlreadyEnabled if two_factor_enabled?

    secret = ROTP::Base32.random
    update!(
      otp_secret_ciphertext: self.class.otp_encryptor.encrypt_and_sign(secret),
      otp_last_used_timestamp: nil
    )
    secret
  end

  def otp_secret
    return nil if otp_secret_ciphertext.blank?

    self.class.otp_encryptor.decrypt_and_verify(otp_secret_ciphertext)
  rescue ActiveSupport::MessageEncryptor::InvalidMessage
    nil
  end

  def otp_provisioning_uri
    secret = otp_secret
    secret && ROTP::TOTP.new(secret, issuer: OTP_ISSUER).provisioning_uri(email)
  end

  # Activa la verificación con el primer código de la app.
  # Devuelve [:ok, códigos de respaldo en claro], [:invalid, nil] o [:locked, nil].
  def enable_two_factor!(code)
    with_lock do
      next [:locked, nil] if two_factor_locked?
      next [:invalid, nil] if two_factor_enabled? || otp_secret.nil?
      next [register_two_factor_failure!, nil] unless consume_otp(code)

      codes = build_backup_codes
      update!(
        otp_enabled_at: Time.current,
        otp_backup_code_digests: codes.map { |c| self.class.backup_code_digest(c) },
        otp_backup_codes_generated_at: Time.current,
        otp_failed_attempts: 0,
        otp_locked_until: nil
      )
      [:ok, codes]
    end
  end

  # Revisa el código de la app o un código de respaldo (que se gasta).
  # Devuelve :otp, :backup_code, :invalid o :locked.
  def authenticate_two_factor(code: nil, backup_code: nil)
    with_lock do
      next :locked if two_factor_locked?
      next :invalid unless two_factor_enabled?

      method = if backup_code.present?
        consume_backup_code(backup_code) ? :backup_code : nil
      elsif consume_otp(code)
        :otp
      end
      next register_two_factor_failure! unless method

      update!(otp_failed_attempts: 0, otp_locked_until: nil)
      method
    end
  end

  # Códigos de respaldo nuevos (los anteriores dejan de servir). Pide un código de la app.
  def regenerate_backup_codes!(code)
    with_lock do
      next [:locked, nil] if two_factor_locked?
      next [:invalid, nil] unless two_factor_enabled?
      next [register_two_factor_failure!, nil] unless consume_otp(code)

      codes = build_backup_codes
      update!(
        otp_backup_code_digests: codes.map { |c| self.class.backup_code_digest(c) },
        otp_backup_codes_generated_at: Time.current,
        otp_failed_attempts: 0,
        otp_locked_until: nil
      )
      [:ok, codes]
    end
  end

  def reset_two_factor!
    update!(
      otp_secret_ciphertext: nil,
      otp_enabled_at: nil,
      otp_last_used_timestamp: nil,
      otp_backup_code_digests: [],
      otp_backup_codes_generated_at: nil,
      otp_failed_attempts: 0,
      otp_locked_until: nil
    )
  end

  private

  # Un mismo código no sirve dos veces (otp_last_used_timestamp).
  def consume_otp(code)
    digits = code.to_s.gsub(/\s/, '')
    secret = otp_secret
    return false unless secret && digits.match?(/\A\d{6}\z/)

    timestamp = ROTP::TOTP.new(secret).verify(
      digits,
      drift_behind: OTP_DRIFT_SECONDS,
      drift_ahead: OTP_DRIFT_SECONDS,
      after: otp_last_used_timestamp
    )
    return false unless timestamp

    update!(otp_last_used_timestamp: timestamp)
    true
  end

  def consume_backup_code(code)
    return false if self.class.normalize_backup_code(code).blank?

    digest = self.class.backup_code_digest(code)
    digests = Array(otp_backup_code_digests)
    index = digests.index { |d| ActiveSupport::SecurityUtils.secure_compare(d, digest) }
    return false unless index

    update!(otp_backup_code_digests: digests.reject.with_index { |_, i| i == index })
    true
  end

  def register_two_factor_failure!
    attempts = otp_failed_attempts.to_i + 1
    if attempts >= MAX_FAILED_ATTEMPTS
      update!(otp_failed_attempts: 0, otp_locked_until: LOCK_DURATION.from_now)
      :locked
    else
      update!(otp_failed_attempts: attempts)
      :invalid
    end
  end

  def build_backup_codes
    Array.new(BACKUP_CODES_COUNT) do
      chars = Array.new(8) { BACKUP_CODE_ALPHABET[SecureRandom.random_number(BACKUP_CODE_ALPHABET.size)] }
      "#{chars[0, 4].join}-#{chars[4, 4].join}"
    end
  end
end
