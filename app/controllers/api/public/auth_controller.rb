module Api
  module Public
    class AuthController < BaseController
      include InvestorAuthThrottling

      INVALID_CREDENTIALS_MESSAGE = 'Credenciales inválidas'
      GMAIL_HINT = 'Si tu cuenta es de Gmail, ingresá con Google.'
      WRONG_CURRENT_PASSWORD_MESSAGE = 'Contraseña actual incorrecta'

      # Hash de mentira para comparar cuando la cuenta no existe o no tiene
      # clave propia: así la respuesta tarda lo mismo exista o no la cuenta.
      def self.dummy_password_digest
        @dummy_password_digest ||= begin
          cost = ActiveModel::SecurePassword.min_cost ? BCrypt::Engine::MIN_COST : BCrypt::Engine.cost
          BCrypt::Password.create(SecureRandom.hex(16), cost: cost).to_s
        end
      end

      # Todos los errores de credenciales responden igual (401 y el mismo
      # mensaje), exista o no la cuenta, para no revelar quién es inversor.
      # "Cuenta desactivada" solo se informa si la clave es correcta.
      def login
        permitted = params.permit(:email, :password)
        email = permitted[:email].to_s.strip.downcase
        password = permitted[:password].to_s

        if email.blank? || password.blank?
          return render_error('Email y contraseña son requeridos', status: :bad_request)
        end

        return if account_attempts_exceeded?(email)

        investor = Investor.find_by(email: email)
        auth_method = login_method_for(investor, email, password)

        unless auth_method
          record_auth_event(action: 'login', email: email, investor: investor, failure_reason: 'invalid_credentials')
          return render_error(invalid_credentials_message(email), status: :unauthorized)
        end

        unless investor.status_active?
          record_auth_event(action: 'login', email: email, investor: investor, auth_method: auth_method,
                            failure_reason: 'inactive')
          return render_error('Tu cuenta está desactivada', status: :forbidden)
        end

        record_auth_event(action: 'login', email: email, investor: investor, auth_method: auth_method, success: true)
        render json: {
          investor: PublicAuthInvestorSerializer.new(investor).as_json
        }
      end

      # Solo la clave propia del inversor vale como "contraseña actual".
      # La clave compartida sirve para entrar, pero no para cambiar la clave.
      def change_password
        permitted = params.permit(:email, :current_password, :new_password)
        email = permitted[:email].to_s.strip.downcase
        current_password = permitted[:current_password].to_s
        new_password = permitted[:new_password].to_s

        if email.blank? || current_password.blank? || new_password.blank?
          return render_error('Todos los campos son requeridos', status: :bad_request)
        end

        return if account_attempts_exceeded?(email)

        if new_password.length < 6
          return render_error('La nueva contraseña debe tener al menos 6 caracteres', status: :unprocessable_content)
        end

        investor = Investor.find_by(email: email)

        unless own_password_valid?(investor, current_password)
          used_shared = investor.present? && shared_investor_password_matches?(current_password)
          record_auth_event(
            action: 'change_password', email: email, investor: investor,
            auth_method: used_shared ? 'shared_password' : nil,
            failure_reason: used_shared ? 'shared_password_not_allowed' : 'invalid_credentials'
          )
          return render_error(WRONG_CURRENT_PASSWORD_MESSAGE, status: :unauthorized)
        end

        investor.update!(password: new_password)
        record_auth_event(action: 'change_password', email: email, investor: investor, auth_method: 'own_password',
                          success: true)

        render json: { message: 'Contraseña actualizada correctamente' }
      end

      private

      def invalid_credentials_message(email)
        return INVALID_CREDENTIALS_MESSAGE unless gmail_or_googlemail?(email)

        "#{INVALID_CREDENTIALS_MESSAGE}. #{GMAIL_HINT}"
      end

      # 'own_password', 'shared_password' o nil si las credenciales no valen.
      # Las cuentas Gmail sin clave propia solo entran con Google.
      def login_method_for(investor, email, password)
        return 'own_password' if own_password_valid?(investor, password)
        return nil if investor.nil?
        return nil if gmail_or_googlemail?(email) && investor.password_digest.blank?

        'shared_password' if shared_investor_password_matches?(password)
      end

      def own_password_valid?(investor, password)
        if investor.nil? || investor.password_digest.blank?
          BCrypt::Password.new(self.class.dummy_password_digest).is_password?(password)
          return false
        end

        investor.authenticate(password).present?
      end

      def record_auth_event(action:, email:, investor:, auth_method: nil, success: false, failure_reason: nil)
        InvestorLoginEvent.create!(
          action: action,
          email: email.truncate(255, omission: ''),
          investor_id: investor&.id,
          auth_method: auth_method,
          success: success,
          failure_reason: failure_reason,
          ip: request.remote_ip,
          user_agent: request.user_agent.to_s.truncate(500, omission: '').presence
        )
      rescue StandardError => e
        # Que un problema al anotar no deje a nadie sin poder entrar.
        Rails.logger.error("[investor-auth] no se pudo registrar el intento: #{e.class}: #{e.message}")
      end

      def gmail_or_googlemail?(email)
        domain = email.to_s.split('@', 2).last
        %w[gmail.com googlemail.com].include?(domain)
      end

      def shared_investor_login_password
        ENV['INVESTOR_SHARED_LOGIN_PASSWORD'].to_s
      end

      def shared_investor_password_matches?(password)
        shared = shared_investor_login_password
        return false if shared.blank?

        p = password.to_s
        return false unless shared.bytesize == p.bytesize

        ActiveSupport::SecurityUtils.secure_compare(shared, p)
      end
    end
  end
end
