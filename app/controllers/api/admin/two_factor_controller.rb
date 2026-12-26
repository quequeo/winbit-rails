module Api
  module Admin
    # Activación y verificación del código de la app autenticadora. Estas rutas
    # se usan antes de pasar la verificación, salvo generar códigos de respaldo nuevos.
    class TwoFactorController < BaseController
      skip_before_action :require_two_factor!, except: [:regenerate_backup_codes]

      INVALID_CODE_MESSAGE = 'El código no es correcto. Revisá que sea el que muestra ahora la app.'
      INVALID_BACKUP_CODE_MESSAGE = 'Ese código de respaldo no es válido o ya se usó.'

      def show
        render json: { data: status_payload }
      end

      def setup
        if current_user.two_factor_enabled?
          return render_error('La verificación en dos pasos ya está activada', status: :conflict)
        end

        secret = current_user.begin_two_factor_setup!
        uri = current_user.otp_provisioning_uri
        render json: {
          data: {
            secret: secret,
            otpauthUri: uri,
            qrSvg: RQRCode::QRCode.new(uri).as_svg(module_size: 4, standalone: true, use_path: true, viewbox: true),
          },
        }
      end

      def enable
        if current_user.two_factor_enabled?
          return render_error('La verificación en dos pasos ya está activada', status: :conflict)
        end
        if current_user.otp_secret.nil?
          return render_error('Primero generá el código QR', status: :unprocessable_entity)
        end

        result, codes = current_user.enable_two_factor!(params[:code])
        return render_failure(result, INVALID_CODE_MESSAGE) unless result == :ok

        mark_two_factor_verified!
        log_and_notify('enable_admin_two_factor', :enabled)
        render json: { data: { backupCodes: codes } }
      end

      def verify
        unless current_user.two_factor_enabled?
          return render json: { error: 'Primero activá la verificación en dos pasos', code: 'two_factor_setup_required' },
                        status: :unprocessable_entity
        end

        backup_code = params[:backup_code].presence
        result = current_user.authenticate_two_factor(code: params[:code], backup_code: backup_code)
        unless %i[otp backup_code].include?(result)
          return render_failure(result, backup_code ? INVALID_BACKUP_CODE_MESSAGE : INVALID_CODE_MESSAGE)
        end

        mark_two_factor_verified!
        log_and_notify('use_admin_backup_code', :backup_code_used) if result == :backup_code
        render json: {
          data: {
            verified: true,
            usedBackupCode: result == :backup_code,
            backupCodesRemaining: current_user.backup_codes_remaining,
          },
        }
      end

      def regenerate_backup_codes
        result, codes = current_user.regenerate_backup_codes!(params[:code])
        return render_failure(result, INVALID_CODE_MESSAGE) unless result == :ok

        log_and_notify('regenerate_admin_backup_codes', :backup_codes_regenerated)
        render json: { data: { backupCodes: codes } }
      end

      private

      def status_payload
        {
          email: current_user.email,
          enabled: current_user.two_factor_enabled?,
          setupRequired: !current_user.two_factor_enabled?,
          verified: two_factor_verified?,
          locked: current_user.two_factor_locked?,
          backupCodesRemaining: current_user.backup_codes_remaining,
        }
      end

      def render_failure(result, invalid_message)
        if result == :locked
          response.set_header('Retry-After', UserTwoFactor::LOCK_DURATION.to_i.to_s)
          return render json: {
            error: "Demasiados intentos. Esperá #{UserTwoFactor::LOCK_DURATION.in_minutes.to_i} minutos y probá de nuevo.",
            code: 'two_factor_locked',
          }, status: :too_many_requests
        end

        render json: { error: invalid_message, code: 'invalid_two_factor_code' }, status: :unprocessable_entity
      end

      def log_and_notify(action, event)
        ActivityLogger.log(user: current_user, action: action, target: current_user)
        AdminMailer.two_factor_notice(current_user, event, ip: request.remote_ip).deliver_now
      rescue StandardError => e
        # El aviso por mail no debe impedir el ingreso; queda anotado.
        Rails.logger.error("[admin-2fa] no se pudo enviar el aviso (#{event}): #{e.class}: #{e.message}")
      end
    end
  end
end
