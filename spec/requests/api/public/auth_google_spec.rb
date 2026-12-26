require 'rails_helper'

RSpec.describe 'Public Auth with Google (Firebase ID token)', type: :request do
  let(:project_id) { 'winbit-test-project' }
  let(:kid) { 'test-key-1' }
  let(:rsa_key) { OpenSSL::PKey::RSA.generate(2048) }
  let(:certificate) do
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = 1
    cert.subject = cert.issuer = OpenSSL::X509::Name.parse('/CN=securetoken-test')
    cert.public_key = rsa_key.public_key
    cert.not_before = 1.day.ago
    cert.not_after = 1.day.from_now
    cert.sign(rsa_key, OpenSSL::Digest.new('SHA256'))
    cert
  end
  let(:firebase_project_env) { project_id }

  let!(:investor) do
    Investor.create!(email: 'gina@gmail.com', name: 'Gina Test', status: 'ACTIVE').tap do |inv|
      Portfolio.create!(investor: inv, current_balance: 100, total_invested: 100)
    end
  end

  before do
    allow(ENV).to receive(:[]).and_wrap_original do |method, key|
      key == 'FIREBASE_PROJECT_ID' ? firebase_project_env : method.call(key)
    end
    allow(FirebaseIdTokenVerifier).to receive(:fetch_certs).and_return(kid => certificate.to_pem)
  end

  def json
    JSON.parse(response.body)
  end

  def claims(overrides = {})
    now = Time.current.to_i
    {
      'iss' => "https://securetoken.google.com/#{project_id}",
      'aud' => project_id,
      'auth_time' => now - 60,
      'user_id' => 'firebase-uid-1',
      'sub' => 'firebase-uid-1',
      'iat' => now - 60,
      'exp' => now + 3600,
      'email' => 'gina@gmail.com',
      'email_verified' => true,
      'firebase' => { 'identities' => {}, 'sign_in_provider' => 'google.com' },
    }.merge(overrides)
  end

  def id_token(payload = claims, key: rsa_key, header_kid: kid)
    JWT.encode(payload, key, 'RS256', { kid: header_kid })
  end

  def post_google(token)
    post '/api/public/v1/auth/google', params: { idToken: token }, as: :json
  end

  it 'returns a session token for a valid Google sign-in' do
    post_google(id_token)

    expect(response).to have_http_status(:ok)
    expect(json['token']).to be_present
    expect(json.dig('investor', 'email')).to eq('gina@gmail.com')
    expect(InvestorSession.last.auth_method).to eq('google')
    expect(InvestorLoginEvent.last).to have_attributes(action: 'login', auth_method: 'google', success: true)

    get '/api/public/v1/investor/me', headers: { 'Authorization' => "Bearer #{json['token']}" }
    expect(response).to have_http_status(:ok)
    expect(json.dig('data', 'investor', 'email')).to eq('gina@gmail.com')
  end

  it 'matches the investor email without caring about case' do
    post_google(id_token(claims('email' => 'Gina@Gmail.com')))

    expect(response).to have_http_status(:ok)
  end

  it 'rejects an anonymous Firebase session' do
    post_google(id_token(claims('firebase' => { 'sign_in_provider' => 'anonymous' })))

    expect(response).to have_http_status(:unauthorized)
    expect(json['code']).to eq('invalid_google_token')
    expect(InvestorSession.count).to eq(0)
  end

  it 'rejects a token of another Firebase project' do
    post_google(id_token(claims('aud' => 'other-project', 'iss' => 'https://securetoken.google.com/other-project')))

    expect(response).to have_http_status(:unauthorized)
  end

  it 'rejects a token with the right audience but another issuer' do
    post_google(id_token(claims('iss' => 'https://securetoken.google.com/other-project')))

    expect(response).to have_http_status(:unauthorized)
  end

  it 'rejects an expired token' do
    post_google(id_token(claims('iat' => 2.hours.ago.to_i, 'exp' => 1.hour.ago.to_i, 'auth_time' => 2.hours.ago.to_i)))

    expect(response).to have_http_status(:unauthorized)
  end

  it 'rejects a token issued in the future' do
    post_google(id_token(claims('iat' => 1.hour.from_now.to_i)))

    expect(response).to have_http_status(:unauthorized)
  end

  it 'rejects a token signed with another key' do
    post_google(id_token(claims, key: OpenSSL::PKey::RSA.generate(2048)))

    expect(response).to have_http_status(:unauthorized)
  end

  it 'rejects a token with an unknown key id' do
    post_google(id_token(claims, header_kid: 'unknown-kid'))

    expect(response).to have_http_status(:unauthorized)
  end

  it 'rejects an unsigned token' do
    post_google(JWT.encode(claims, nil, 'none'))

    expect(response).to have_http_status(:unauthorized)
  end

  it 'rejects a token whose email is not verified' do
    post_google(id_token(claims('email_verified' => false)))

    expect(response).to have_http_status(:unauthorized)
  end

  it 'rejects a token without subject' do
    post_google(id_token(claims('sub' => '')))

    expect(response).to have_http_status(:unauthorized)
  end

  it 'rejects an empty token' do
    post_google('')

    expect(response).to have_http_status(:unauthorized)
  end

  it 'answers 403 not_registered when the email is not an investor' do
    post_google(id_token(claims('email' => 'stranger@gmail.com')))

    expect(response).to have_http_status(:forbidden)
    expect(json['code']).to eq('not_registered')
  end

  it 'answers 403 inactive for an inactive investor' do
    investor.update!(status: 'INACTIVE')

    post_google(id_token)

    expect(response).to have_http_status(:forbidden)
    expect(json['code']).to eq('inactive')
    expect(InvestorSession.count).to eq(0)
  end

  context 'when FIREBASE_PROJECT_ID is not configured' do
    let(:firebase_project_env) { nil }

    it 'answers 503 so the app keeps working without a token' do
      post_google(id_token)

      expect(response).to have_http_status(:service_unavailable)
      expect(json['code']).to eq('google_unavailable')
    end
  end
end

RSpec.describe FirebaseIdTokenVerifier do
  describe '.certs_ttl' do
    it 'uses the max-age of Cache-Control' do
      expect(described_class.certs_ttl('public, max-age=19302, must-revalidate')).to eq(19_302.seconds)
    end

    it 'falls back to one hour' do
      expect(described_class.certs_ttl(nil)).to eq(1.hour)
    end
  end

  describe '.fetch_certs' do
    it 'reads the certificates from Google and caches them' do
      response = instance_double(Net::HTTPOK, body: '{"k1":"PEM"}')
      allow(response).to receive(:is_a?).with(Net::HTTPSuccess).and_return(true)
      allow(response).to receive(:[]).with('Cache-Control').and_return('max-age=600')
      allow(Net::HTTP).to receive(:get_response).and_return(response)

      expect(described_class.fetch_certs).to eq('k1' => 'PEM')
    end

    it 'raises InvalidToken when Google does not answer' do
      allow(Net::HTTP).to receive(:get_response).and_raise(SocketError)

      expect { described_class.fetch_certs }.to raise_error(FirebaseIdTokenVerifier::InvalidToken)
    end
  end
end
