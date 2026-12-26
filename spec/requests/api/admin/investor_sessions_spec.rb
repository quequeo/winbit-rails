require 'rails_helper'

RSpec.describe 'Admin investor sessions', type: :request do
  let!(:admin) { User.create!(email: 'admin@test.com', name: 'Admin', role: 'ADMIN', provider: 'google_oauth2', uid: '1') }
  let!(:investor) { Investor.create!(email: 'dani@example.com', name: 'Dani', status: 'ACTIVE', password: 'secret123') }
  let!(:other) { Investor.create!(email: 'eli@example.com', name: 'Eli', status: 'ACTIVE') }

  def json
    JSON.parse(response.body)
  end

  def open_session(inv)
    InvestorSession.issue!(investor: inv, auth_method: 'own_password').last
  end

  context 'when logged in' do
    before { login_as(admin, scope: :user) }
    after { logout(:user) }

    describe 'POST /api/admin/investors/:id/revoke_sessions' do
      it 'closes every session of the investor and logs it' do
        open_session(investor)
        open_session(investor)
        other_token = open_session(other)

        post "/api/admin/investors/#{investor.id}/revoke_sessions"

        expect(response).to have_http_status(:ok)
        expect(json.dig('data', 'revoked')).to eq(2)
        expect(InvestorSession.active.where(investor: investor)).to be_empty
        expect(InvestorSession.where(investor: investor).pluck(:revoked_reason).uniq).to eq([ 'admin' ])
        expect(InvestorSession.find_by_token(other_token)).to be_present

        log = ActivityLog.last
        expect(log.action).to eq('revoke_investor_sessions')
        expect(log.target).to eq(investor)
      end

      it 'answers 404 for an unknown investor' do
        post '/api/admin/investors/missing/revoke_sessions'

        expect(response).to have_http_status(:not_found)
      end
    end

    describe 'PATCH /api/admin/investors/:id with a new password' do
      it 'closes every session of the investor' do
        open_session(investor)

        patch "/api/admin/investors/#{investor.id}", params: { email: investor.email, name: investor.name, password: 'newone123' }

        expect(response).to have_http_status(:no_content)
        expect(InvestorSession.active.where(investor: investor)).to be_empty
      end

      it 'keeps the sessions when the password does not change' do
        open_session(investor)

        patch "/api/admin/investors/#{investor.id}", params: { email: investor.email, name: 'Dani Nuevo' }

        expect(response).to have_http_status(:no_content)
        expect(InvestorSession.active.where(investor: investor).count).to eq(1)
      end
    end

    describe 'GET /api/admin/investors' do
      it 'includes how many open sessions each investor has' do
        open_session(investor)
        open_session(investor)

        get '/api/admin/investors'

        rows = json['data'].index_by { |row| row['email'] }
        expect(rows['dani@example.com']['activeSessionsCount']).to eq(2)
        expect(rows['eli@example.com']['activeSessionsCount']).to eq(0)
      end
    end

    describe 'GET /api/admin/app_security' do
      it 'summarizes the migration to session tokens' do
        open_session(investor)
        LegacyPublicApiCall.record!(endpoint: 'investors#show', email: 'eli@example.com', ip: '1.1.1.1', user_agent: 'x')
        LegacyPublicApiCall.record!(endpoint: 'investors#show', email: 'eli@example.com', ip: '1.1.1.1', user_agent: 'x')

        get '/api/admin/app_security'

        expect(response).to have_http_status(:ok)
        data = json['data']
        expect(data['tokenRequired']).to be(false)
        expect(data['activeSessions']).to eq(1)
        expect(data['investorsWithSession']).to eq(1)
        expect(data.dig('legacyCalls', 'totalCalls')).to eq(2)
        expect(data.dig('legacyCalls', 'emails')).to eq(1)
      end
    end
  end

  context 'when not logged in' do
    it 'rejects closing sessions' do
      post "/api/admin/investors/#{investor.id}/revoke_sessions"

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
