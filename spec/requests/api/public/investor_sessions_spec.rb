require 'rails_helper'

RSpec.describe 'Public API investor sessions', type: :request do
  let!(:investor) do
    Investor.create!(email: 'ana@example.com', name: 'Ana Test', status: 'ACTIVE', password: 'secret123').tap do |inv|
      Portfolio.create!(investor: inv, current_balance: 1000, total_invested: 900)
    end
  end
  let!(:other) do
    Investor.create!(email: 'beto@example.com', name: 'Beto Test', status: 'ACTIVE', password: 'other123').tap do |inv|
      Portfolio.create!(investor: inv, current_balance: 500, total_invested: 500)
    end
  end

  let(:require_token) { nil }

  # El before de cada ejemplo puede viajar en el tiempo: la llave se crea antes.
  let!(:token) { token_for(investor) }

  before do
    allow(ENV).to receive(:[]).and_wrap_original do |method, key|
      key == 'PUBLIC_API_REQUIRE_TOKEN' ? require_token : method.call(key)
    end
  end

  def json
    JSON.parse(response.body)
  end

  def token_for(inv)
    InvestorSession.issue!(investor: inv, auth_method: 'own_password').last
  end

  def auth(token)
    { 'Authorization' => "Bearer #{token}" }
  end

  describe 'POST /api/public/v1/auth/login' do
    it 'returns a session token and stores only its digest' do
      post '/api/public/v1/auth/login', params: { email: 'ana@example.com', password: 'secret123' }

      expect(response).to have_http_status(:ok)
      new_token = json['token']
      expect(new_token).to be_present
      expect(json['expiresAt']).to be_present
      expect(json.dig('investor', 'email')).to eq('ana@example.com')

      session = InvestorSession.find_by(token_digest: Digest::SHA256.hexdigest(new_token))
      expect(session.investor).to eq(investor)
      expect(session.auth_method).to eq('own_password')
      expect(InvestorSession.where(token_digest: new_token)).to be_empty
      expect(session.expires_at).to be_within(1.minute).of(30.days.from_now)
    end

    it 'does not create a session with wrong credentials' do
      expect do
        post '/api/public/v1/auth/login', params: { email: 'ana@example.com', password: 'wrong' }
      end.not_to change(InvestorSession, :count)

      expect(response).to have_http_status(:unauthorized)
    end

    it 'does not create a session for an inactive investor' do
      investor.update!(status: 'INACTIVE')

      expect do
        post '/api/public/v1/auth/login', params: { email: 'ana@example.com', password: 'secret123' }
      end.not_to change(InvestorSession, :count)

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'with a session token' do
    it 'GET investor/me returns the data of the token owner' do
      get '/api/public/v1/investor/me', headers: auth(token)

      expect(response).to have_http_status(:ok)
      expect(json.dig('data', 'investor', 'email')).to eq('ana@example.com')
    end

    it 'GET investor/:email accepts the email of the token owner' do
      get "/api/public/v1/investor/#{CGI.escape('ana@example.com')}", headers: auth(token)

      expect(response).to have_http_status(:ok)
      expect(json.dig('data', 'investor', 'email')).to eq('ana@example.com')
    end

    it 'GET investor/:email rejects the email of another investor' do
      get "/api/public/v1/investor/#{CGI.escape('beto@example.com')}", headers: auth(token)

      expect(response).to have_http_status(:forbidden)
      expect(json['error']).to eq('No tenés acceso a los datos de otra cuenta')
    end

    it 'GET investor/me/history returns the history of the token owner' do
      get '/api/public/v1/investor/me/history', headers: auth(token)

      expect(response).to have_http_status(:ok)
      expect(json['data']).to be_an(Array)
    end

    it 'GET investor/:email/history rejects another investor' do
      get "/api/public/v1/investor/#{CGI.escape('beto@example.com')}/history", headers: auth(token)

      expect(response).to have_http_status(:forbidden)
    end

    it 'GET investor/:email/withdrawal_fee_preview rejects another investor' do
      get "/api/public/v1/investor/#{CGI.escape('beto@example.com')}/withdrawal_fee_preview",
          params: { amount: 10 }, headers: auth(token)

      expect(response).to have_http_status(:forbidden)
    end

    it 'GET investor/me/withdrawal_fee_preview works with the token' do
      get '/api/public/v1/investor/me/withdrawal_fee_preview', params: { amount: 10 }, headers: auth(token)

      expect(response).to have_http_status(:ok)
      expect(json.dig('data', 'withdrawalAmount')).to eq(10.0)
    end

    it 'GET investor/:email/monthly_report rejects another investor' do
      get "/api/public/v1/investor/#{CGI.escape('beto@example.com')}/monthly_report",
          params: { month: '2026-07' }, headers: auth(token)

      expect(response).to have_http_status(:forbidden)
    end

    it 'GET investor/me/monthly_report looks up the report of the token owner' do
      get '/api/public/v1/investor/me/monthly_report', params: { month: '2026-07' }, headers: auth(token)

      expect(response).to have_http_status(:not_found)
      expect(json['error']).to eq('Reporte no encontrado')
    end

    it 'POST requests creates the request for the token owner without an email' do
      post '/api/public/v1/requests',
           params: { type: 'DEPOSIT', amount: 50, method: 'CASH_USD' },
           headers: auth(token), as: :json

      expect(response).to have_http_status(:created)
      expect(InvestorRequest.last.investor).to eq(investor)
    end

    it 'POST requests rejects a request in the name of another investor' do
      expect do
        post '/api/public/v1/requests',
             params: { email: 'beto@example.com', type: 'WITHDRAWAL', amount: 50, method: 'USDT',
                       network: 'TRC20', walletAddress: 'TXYZ' },
             headers: auth(token), as: :json
      end.not_to change(InvestorRequest, :count)

      expect(response).to have_http_status(:forbidden)
    end

    it 'POST requests/:id/cancel cancels only requests of the token owner' do
      own = InvestorRequest.create!(investor: investor, request_type: 'DEPOSIT', amount: 10, method: 'CASH_USD',
                                    status: 'PENDING', requested_at: Time.current)
      foreign = InvestorRequest.create!(investor: other, request_type: 'DEPOSIT', amount: 10, method: 'CASH_USD',
                                        status: 'PENDING', requested_at: Time.current)

      post "/api/public/v1/requests/#{foreign.id}/cancel", headers: auth(token), as: :json
      expect(response).to have_http_status(:not_found)
      expect(foreign.reload.status).to eq('PENDING')

      post "/api/public/v1/requests/#{foreign.id}/cancel", params: { email: 'beto@example.com' },
                                                           headers: auth(token), as: :json
      expect(response).to have_http_status(:forbidden)
      expect(foreign.reload.status).to eq('PENDING')

      post "/api/public/v1/requests/#{own.id}/cancel", headers: auth(token), as: :json
      expect(response).to have_http_status(:ok)
      expect(own.reload.status).to eq('CANCELLED')
    end

    it 'POST push/subscriptions subscribes the token owner and rejects another email' do
      allow(PushNotifications::Send).to receive(:configured?).and_return(true)
      subscription = { endpoint: 'https://push.example.com/abc', keys: { p256dh: 'p', auth: 'a' } }

      post '/api/public/v1/push/subscriptions', params: subscription.merge(email: 'beto@example.com'),
                                                headers: auth(token), as: :json
      expect(response).to have_http_status(:forbidden)

      post '/api/public/v1/push/subscriptions', params: subscription, headers: auth(token), as: :json
      expect(response).to have_http_status(:created)
      expect(PushSubscription.last.investor).to eq(investor)
    end

    it 'DELETE push/subscriptions only removes subscriptions of the token owner' do
      PushSubscription.create!(investor: other, endpoint: 'https://push.example.com/beto', p256dh: 'p', auth: 'a')

      delete '/api/public/v1/push/subscriptions', params: { endpoint: 'https://push.example.com/beto' },
                                                  headers: auth(token), as: :json

      expect(response).to have_http_status(:no_content)
      expect(PushSubscription.count).to eq(1)
    end

    it 'does not record the call as legacy' do
      expect do
        get '/api/public/v1/investor/me', headers: auth(token)
      end.not_to change(LegacyPublicApiCall, :count)
    end

    it 'slides the expiration when the session is used after an hour' do
      session = InvestorSession.find_by_token(token)

      travel_to(2.days.from_now) do
        get '/api/public/v1/investor/me', headers: auth(token)

        expect(response).to have_http_status(:ok)
        expect(session.reload.expires_at).to be_within(1.minute).of(30.days.from_now)
      end
    end

    it 'rejects an expired token with 401' do
      token
      travel_to(31.days.from_now) do
        get '/api/public/v1/investor/me', headers: auth(token)

        expect(response).to have_http_status(:unauthorized)
        expect(json['code']).to eq('session_required')
      end
    end

    it 'rejects a revoked token with 401' do
      InvestorSession.find_by_token(token).revoke!(reason: 'admin')

      get '/api/public/v1/investor/me', headers: auth(token)

      expect(response).to have_http_status(:unauthorized)
      expect(json['code']).to eq('session_required')
    end

    it 'rejects an unknown token with 401, even in coexistence mode' do
      get "/api/public/v1/investor/#{CGI.escape('ana@example.com')}", headers: auth('not-a-real-token')

      expect(response).to have_http_status(:unauthorized)
    end

    it 'rejects the token of an investor that was deactivated' do
      investor.update!(status: 'INACTIVE')

      get '/api/public/v1/investor/me', headers: auth(token)

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'POST /api/public/v1/auth/logout' do
    it 'closes the session of this device only' do
      token = token_for(investor)
      other_device = token_for(investor)

      post '/api/public/v1/auth/logout', headers: auth(token)
      expect(response).to have_http_status(:no_content)

      get '/api/public/v1/investor/me', headers: auth(token)
      expect(response).to have_http_status(:unauthorized)

      get '/api/public/v1/investor/me', headers: auth(other_device)
      expect(response).to have_http_status(:ok)
    end

    it 'answers 204 without a token' do
      post '/api/public/v1/auth/logout'

      expect(response).to have_http_status(:no_content)
    end
  end

  describe 'POST /api/public/v1/auth/change_password' do
    it 'closes the other sessions and keeps this one' do
      token = token_for(investor)
      other_device = token_for(investor)

      post '/api/public/v1/auth/change_password',
           params: { current_password: 'secret123', new_password: 'newpass123' }, headers: auth(token)

      expect(response).to have_http_status(:ok)
      expect(investor.reload.authenticate('newpass123')).to be_truthy

      get '/api/public/v1/investor/me', headers: auth(token)
      expect(response).to have_http_status(:ok)
      get '/api/public/v1/investor/me', headers: auth(other_device)
      expect(response).to have_http_status(:unauthorized)
    end

    it 'rejects changing the password of another investor with the token' do
      token = token_for(investor)

      post '/api/public/v1/auth/change_password',
           params: { email: 'beto@example.com', current_password: 'other123', new_password: 'hacked123' },
           headers: auth(token)

      expect(response).to have_http_status(:forbidden)
      expect(other.reload.authenticate('other123')).to be_truthy
    end

    it 'closes every session when changed without a token (old app)' do
      token = token_for(investor)

      post '/api/public/v1/auth/change_password',
           params: { email: 'ana@example.com', current_password: 'secret123', new_password: 'newpass123' }

      expect(response).to have_http_status(:ok)
      get '/api/public/v1/investor/me', headers: auth(token)
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'coexistence mode (PUBLIC_API_REQUIRE_TOKEN off)' do
    it 'still answers the old request by email and records it' do
      get "/api/public/v1/investor/#{CGI.escape('ana@example.com')}"
      get "/api/public/v1/investor/#{CGI.escape('ana@example.com')}"

      expect(response).to have_http_status(:ok)
      call = LegacyPublicApiCall.find_by(endpoint: 'investors#show', email: 'ana@example.com')
      expect(call.calls).to eq(2)
      expect(call.day).to eq(Date.current)
    end

    it 'records old requests that carry the email in the body' do
      post '/api/public/v1/requests',
           params: { email: 'ana@example.com', type: 'DEPOSIT', amount: 50, method: 'CASH_USD' }, as: :json

      expect(response).to have_http_status(:created)
      expect(LegacyPublicApiCall.find_by(endpoint: 'requests#create').email).to eq('ana@example.com')
    end

    it 'does not record the login itself as a legacy call' do
      post '/api/public/v1/auth/login', params: { email: 'ana@example.com', password: 'secret123' }

      expect(LegacyPublicApiCall.count).to eq(0)
    end

    it 'requires a token for investor/me' do
      get '/api/public/v1/investor/me'

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'door closed (PUBLIC_API_REQUIRE_TOKEN=true)' do
    let(:require_token) { 'true' }

    it 'rejects the old request by email with 401' do
      get "/api/public/v1/investor/#{CGI.escape('ana@example.com')}"

      expect(response).to have_http_status(:unauthorized)
      expect(json['code']).to eq('session_required')
    end

    it 'rejects creating a request without a token' do
      expect do
        post '/api/public/v1/requests',
             params: { email: 'ana@example.com', type: 'DEPOSIT', amount: 50, method: 'CASH_USD' }, as: :json
      end.not_to change(InvestorRequest, :count)

      expect(response).to have_http_status(:unauthorized)
    end

    it 'rejects the other public endpoints without a token' do
      get '/api/public/v1/wallets'

      expect(response).to have_http_status(:unauthorized)
    end

    it 'still lets the investor log in, read the push config and ask for a password reset' do
      post '/api/public/v1/auth/login', params: { email: 'ana@example.com', password: 'secret123' }
      expect(response).to have_http_status(:ok)

      get '/api/public/v1/push/config'
      expect(response).to have_http_status(:ok)

      post '/api/public/v1/auth/password_reset', params: { email: 'ana@example.com' }
      expect(response).to have_http_status(:ok)
    end

    it 'answers with a valid token' do
      get '/api/public/v1/investor/me', headers: auth(token_for(investor))

      expect(response).to have_http_status(:ok)
    end
  end
end
