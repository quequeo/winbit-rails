# Interruptor de emergencia: con la pausa prendida no se crean solicitudes de
# retiro ni se aprueban las pendientes. Los depósitos siguen igual.
# El estado vive en un AppSetting; si no existe, los retiros están habilitados.
class WithdrawalsPause
  KEY = 'withdrawals_pause'
  ERROR_CODE = 'withdrawals_paused'
  REASON_MAX_LENGTH = 500

  INVESTOR_MESSAGE = 'Los retiros están pausados momentáneamente por una revisión de seguridad. ' \
                     'Tus fondos están a salvo. Te avisamos apenas se reanuden.'
  ADMIN_MESSAGE = 'Los retiros están pausados. Para aprobar retiros, un Super Admin tiene que reanudarlos desde Configuración.'

  class Active < StandardError
    def initialize(message = ADMIN_MESSAGE)
      super
    end
  end

  class InvalidChange < StandardError; end

  class << self
    def active?
      state[:paused]
    end

    def state
      raw = AppSetting.get(KEY)
      raw = {} unless raw.is_a?(Hash)

      {
        paused: raw['paused'] == true,
        reason: raw['reason'],
        changed_at: raw['changed_at'],
        changed_by: raw['changed_by'],
      }
    end

    def ensure_inactive!
      raise Active if active?
    end

    def change!(paused:, reason:, user:)
      reason = reason.to_s.strip
      raise InvalidChange, 'Escribí el motivo del cambio' if reason.blank?
      raise InvalidChange, "El motivo no puede superar los #{REASON_MAX_LENGTH} caracteres" if reason.length > REASON_MAX_LENGTH
      raise InvalidChange, paused ? 'Los retiros ya están pausados' : 'Los retiros ya están habilitados' if active? == paused

      setting = AppSetting.set(
        KEY,
        { paused: paused, reason: reason, changed_at: Time.current.iso8601, changed_by: user.email },
        description: 'Pausa de emergencia de los retiros'
      )

      ActivityLogger.log(
        user: user,
        action: paused ? 'pause_withdrawals' : 'resume_withdrawals',
        target: setting,
        metadata: { reason: reason }
      )

      setting
    end
  end
end
