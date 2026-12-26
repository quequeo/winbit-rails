# frozen_string_literal: true

require 'net/http'

# Verifica la constancia firmada (ID token) que entrega Firebase cuando el
# inversor entra con Google: firma de Google (RS256, claves públicas de
# securetoken), proyecto (aud/iss = FIREBASE_PROJECT_ID), vigencia, mail
# verificado y que el ingreso sea con Google (rechaza sesiones anónimas).
# Devuelve los datos del token o levanta InvalidToken.
class FirebaseIdTokenVerifier
  class InvalidToken < StandardError; end
  class NotConfigured < StandardError; end

  CERTS_URL = 'https://www.googleapis.com/robot/v1/metadata/x509/securetoken@system.gserviceaccount.com'
  CERTS_CACHE_KEY = 'firebase-id-token-certs'
  DEFAULT_CERTS_TTL = 1.hour
  ALLOWED_PROVIDERS = %w[google.com].freeze
  CLOCK_SKEW = 60

  def self.project_id
    ENV['FIREBASE_PROJECT_ID'].to_s.strip.presence
  end

  def self.configured?
    project_id.present?
  end

  def self.call(id_token)
    new(id_token).call
  end

  def initialize(id_token, certs_fetcher: self.class.method(:fetch_certs))
    @id_token = id_token.to_s
    @certs_fetcher = certs_fetcher
  end

  def call
    project = self.class.project_id
    raise NotConfigured, 'FIREBASE_PROJECT_ID no configurado' if project.blank?
    raise InvalidToken, 'token vacío' if @id_token.blank?

    payload, _header = JWT.decode(
      @id_token, nil, true,
      algorithms: [ 'RS256' ],
      aud: project, verify_aud: true,
      iss: "https://securetoken.google.com/#{project}", verify_iss: true,
      verify_iat: true, verify_expiration: true,
      leeway: CLOCK_SKEW
    ) { |header| public_key_for(header['kid']) }

    validate_claims!(payload)
    payload
  rescue JWT::DecodeError => e
    raise InvalidToken, e.message
  end

  # Claves públicas de Google (certificados x509 por kid). Se cachean el tiempo
  # que indica Cache-Control.
  def self.fetch_certs
    cached = Rails.cache.read(CERTS_CACHE_KEY)
    return cached if cached.present?

    response = Net::HTTP.get_response(URI(CERTS_URL))
    raise InvalidToken, "no se pudieron leer las claves de Google (#{response.code})" unless response.is_a?(Net::HTTPSuccess)

    certs = JSON.parse(response.body)
    Rails.cache.write(CERTS_CACHE_KEY, certs, expires_in: certs_ttl(response['Cache-Control']))
    certs
  rescue SocketError, Timeout::Error, SystemCallError, OpenSSL::SSL::SSLError, JSON::ParserError => e
    raise InvalidToken, "no se pudieron leer las claves de Google (#{e.class})"
  end

  def self.certs_ttl(cache_control)
    max_age = cache_control.to_s[/max-age=(\d+)/, 1].to_i
    max_age.positive? ? max_age.seconds : DEFAULT_CERTS_TTL
  end

  private

  def public_key_for(kid)
    raise InvalidToken, 'token sin kid' if kid.blank?

    pem = @certs_fetcher.call[kid]
    raise InvalidToken, 'kid desconocido' if pem.blank?

    OpenSSL::X509::Certificate.new(pem).public_key
  rescue OpenSSL::X509::CertificateError => e
    raise InvalidToken, e.message
  end

  def validate_claims!(payload)
    now = Time.current.to_i
    raise InvalidToken, 'sub vacío' if payload['sub'].to_s.strip.empty?
    raise InvalidToken, 'auth_time en el futuro' if payload['auth_time'].to_i > now + CLOCK_SKEW
    raise InvalidToken, 'mail no verificado' unless payload['email_verified'] == true
    raise InvalidToken, 'sin mail' if payload['email'].to_s.strip.empty?

    provider = payload.dig('firebase', 'sign_in_provider')
    raise InvalidToken, "ingreso no permitido (#{provider})" unless ALLOWED_PROVIDERS.include?(provider)
  end
end
