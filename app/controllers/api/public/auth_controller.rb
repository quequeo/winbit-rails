module Api
  module Public
    class AuthController < BaseController
      include InvestorAuthThrottling

      skip_investor_authentication only: %i[login google password_reset password_reset_confirm]

      INVALID_CREDENTIALS_MESSAGE = 'Credenciales inválidas'
      GMAIL_HINT = 'Si tu cuenta es de Gmail, ingresá con Google.'
      WRONG_CURRENT_PASSWORD_MESSAGE = 'Contraseña actual incorrecta'
      GOOGLE_UNAVAILABLE_MESSAGE = 'El ingreso con Google no está disponible en este momento'
      PASSWORD_RESET_SENT_MESSAGE = 'Si el email corresponde a una cuenta de Winbit, te enviamos un enlace para ' \
                                    'elegir una contraseña nueva. Revisá tu correo (y la carpeta de spam).'
      RESET_LINK_INVALID_MESSAGE = 'El enlace venció o ya se usó. Pedí uno nuevo desde "Olvidé mi contraseña".'
      RESET_REQUEST_LIMIT = 3
      RESET_REQUEST_WINDOW = 1.hour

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
        render_new_session(investor, auth_method: auth_method)
      end

      # Solo la clave propia del inversor vale como "contraseña actual".
      # La clave compartida sirve para entrar, pero no para cambiar la clave.
      def change_password
        permitted = params.permit(:email, :current_password, :new_password)
        email = permitted[:email].to_s.strip.downcase
        current_password = permitted[:current_password].to_s
        new_password = permitted[:new_password].to_s

        if current_investor
          return render_error(EMAIL_MISMATCH_MESSAGE, status: :forbidden) if email.present? && email != current_investor.email

          email = current_investor.email
        end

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
        # Se cierran las sesiones de los demás celulares; la de este sigue abierta.
        InvestorSession.revoke_all_for!(investor, reason: 'password_changed', except: current_investor_session)
        record_auth_event(action: 'change_password', email: email, investor: investor, auth_method: 'own_password',
                          success: true)

        render json: { message: 'Contraseña actualizada correctamente' }
      end

      # Ingreso con Google: la app manda la constancia firmada de Firebase
      # (idToken) y, si es válida y el mail es de un inversor activo, recibe su llave.
      def google
        unless FirebaseIdTokenVerifier.configured?
          Rails.logger.warn('[investor-auth] FIREBASE_PROJECT_ID no configurado: ingreso con Google sin llave')
          return render json: { error: GOOGLE_UNAVAILABLE_MESSAGE, code: 'google_unavailable' }, status: :service_unavailable
        end

        claims = verified_google_claims(params.permit(:idToken)[:idToken])
        return unless claims

        email = claims['email'].to_s.strip.downcase
        investor = Investor.find_by(email: email)

        unless investor
          record_auth_event(action: 'login', email: email, investor: nil, auth_method: 'google', failure_reason: 'not_found')
          return render json: { error: 'Investor not found in database', code: 'not_registered' }, status: :forbidden
        end

        unless investor.status_active?
          record_auth_event(action: 'login', email: email, investor: investor, auth_method: 'google', failure_reason: 'inactive')
          return render json: { error: 'Investor account is not active', code: 'inactive' }, status: :forbidden
        end

        record_auth_event(action: 'login', email: email, investor: investor, auth_method: 'google', success: true)
        render_new_session(investor, auth_method: 'google')
      end

      # Cierra la sesión de este celular. Sin llave no hay nada que cerrar.
      def logout
        current_investor_session&.revoke!(reason: 'logout')
        head :no_content
      end

      # "Olvidé mi contraseña": siempre responde lo mismo, exista o no la cuenta.
      # Si es de un inversor activo, le manda un mail con un enlace que vence en
      # 1 hora y sirve una sola vez.
      def password_reset
        email = params.permit(:email)[:email].to_s.strip.downcase
        return render_error('Ingresá tu email', status: :bad_request) if email.blank?

        if InvestorLoginEvent.recent_reset_requests_for(email, within: RESET_REQUEST_WINDOW) >= RESET_REQUEST_LIMIT
          Rails.logger.warn("[investor-auth] demasiados pedidos de reseteo ip=#{request.remote_ip}")
          return render json: { message: PASSWORD_RESET_SENT_MESSAGE }
        end

        investor = Investor.find_by(email: email)
        sent = investor&.status_active? && deliver_password_reset(investor)
        record_auth_event(action: 'password_reset_request', email: email, investor: investor, success: sent.present?,
                          failure_reason: sent ? nil : (investor ? 'not_sent' : 'not_found'))

        render json: { message: PASSWORD_RESET_SENT_MESSAGE }
      end

      # Con el enlace del mail, elige la clave nueva. Cierra todas las sesiones.
      def password_reset_confirm
        permitted = params.permit(:token, :new_password)
        token = permitted[:token].to_s
        new_password = permitted[:new_password].to_s

        return render_error('Faltan datos', status: :bad_request) if token.blank? || new_password.blank?

        if new_password.length < 6
          return render_error('La nueva contraseña debe tener al menos 6 caracteres', status: :unprocessable_content)
        end

        investor = Investor.find_by_token_for(:password_reset, token)
        unless investor&.status_active?
          return render json: { error: RESET_LINK_INVALID_MESSAGE, code: 'invalid_reset_token' }, status: :unprocessable_content
        end

        investor.update!(password: new_password)
        InvestorSession.revoke_all_for!(investor, reason: 'password_reset')
        record_auth_event(action: 'password_reset', email: investor.email, investor: investor, auth_method: 'own_password',
                          success: true)

        render json: { message: 'Listo, ya podés ingresar con tu nueva contraseña.' }
      end

      private

      def render_new_session(investor, auth_method:)
        session, token = InvestorSession.issue!(
          investor: investor, auth_method: auth_method, ip: request.remote_ip, user_agent: request.user_agent
        )
        render json: {
          investor: PublicAuthInvestorSerializer.new(investor).as_json,
          token: token,
          expiresAt: session.expires_at_iso,
        }
      end

      def verified_google_claims(id_token)
        FirebaseIdTokenVerifier.call(id_token)
      rescue FirebaseIdTokenVerifier::InvalidToken => e
        Rails.logger.warn("[investor-auth] token de Google rechazado: #{e.message}")
        render json: { error: 'No pudimos verificar tu ingreso con Google', code: 'invalid_google_token' },
               status: :unauthorized
        nil
      end

      def deliver_password_reset(investor)
        token = investor.generate_token_for(:password_reset)
        InvestorMailer.password_reset(investor, token).deliver_now
        true
      rescue StandardError => e
        # El mail puede fallar (Resend); se anota y se responde igual.
        Rails.logger.error("[investor-auth] no se pudo enviar el mail de reseteo: #{e.class}: #{e.message}")
        false
      end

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
