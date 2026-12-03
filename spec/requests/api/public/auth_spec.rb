require 'rails_helper'

RSpec.describe 'Public Auth', type: :request do
  let!(:investor) do
    Investor.create!(
      email: 'client@example.com',
      name: 'Test Client',
      status: 'ACTIVE',
      password: 'secret123'
    )
  end

  before do
    allow(ENV).to receive(:[]).and_wrap_original do |method, key|
      key == 'INVESTOR_SHARED_LOGIN_PASSWORD' ? 'SharedLogin1' : method.call(key)
    end
  end

  def json
    JSON.parse(response.body)
  end

  describe 'POST /api/public/auth/login' do
    it 'returns investor data with valid credentials' do
      post '/api/public/auth/login', params: { email: 'client@example.com', password: 'secret123' }

      expect(response).to have_http_status(:ok)
      expect(json.dig('investor', 'email')).to eq('client@example.com')
      expect(json.dig('investor', 'name')).to eq('Test Client')
    end

    it 'returns unauthorized with wrong password' do
      post '/api/public/auth/login', params: { email: 'client@example.com', password: 'wrong' }

      expect(response).to have_http_status(:unauthorized)
      expect(json['error']).to eq('Credenciales inválidas')
    end

    it 'returns unauthorized with non-existent email' do
      post '/api/public/auth/login', params: { email: 'nobody@example.com', password: 'secret123' }

      expect(response).to have_http_status(:unauthorized)
      expect(json['error']).to eq('Credenciales inválidas')
    end

    it 'returns forbidden for inactive investor only when the password is correct' do
      investor.update!(status: 'INACTIVE')

      post '/api/public/auth/login', params: { email: 'client@example.com', password: 'secret123' }

      expect(response).to have_http_status(:forbidden)
      expect(json['error']).to eq('Tu cuenta está desactivada')
    end

    it 'does not reveal an inactive account when the password is wrong' do
      investor.update!(status: 'INACTIVE')

      post '/api/public/auth/login', params: { email: 'client@example.com', password: 'wrong' }

      expect(response).to have_http_status(:unauthorized)
      expect(json['error']).to eq('Credenciales inválidas')
    end

    it 'returns bad request when email or password is missing' do
      post '/api/public/auth/login', params: { email: 'client@example.com' }

      expect(response).to have_http_status(:bad_request)
    end

    it 'rejects password login for @gmail.com without password digest, hinting at Google' do
      Investor.create!(
        email: 'guser@gmail.com',
        name: 'G User',
        status: 'ACTIVE',
      )

      post '/api/public/auth/login', params: { email: 'guser@gmail.com', password: 'secret123' }

      expect(response).to have_http_status(:unauthorized)
      expect(json['error']).to include('Credenciales inválidas')
      expect(json['error']).to include('Google')
    end

    it 'answers the same for a @gmail.com account that does not exist' do
      Investor.create!(email: 'guser@gmail.com', name: 'G User', status: 'ACTIVE')

      post '/api/public/auth/login', params: { email: 'guser@gmail.com', password: 'secret123' }
      existing = [ response.status, json ]

      post '/api/public/auth/login', params: { email: 'nobody@gmail.com', password: 'secret123' }

      expect([ response.status, json ]).to eq(existing)
    end

    it 'does not accept the shared password for @gmail.com without password digest' do
      Investor.create!(email: 'guser@gmail.com', name: 'G User', status: 'ACTIVE')

      post '/api/public/auth/login', params: { email: 'guser@gmail.com', password: 'SharedLogin1' }

      expect(response).to have_http_status(:unauthorized)
    end

    it 'allows password login for @gmail.com when password was configured' do
      Investor.create!(
        email: 'monitoapps@gmail.com',
        name: 'Jaime',
        status: 'ACTIVE',
        password: 'eltiosanti',
      )

      post '/api/public/auth/login', params: { email: 'monitoapps@gmail.com', password: 'eltiosanti' }

      expect(response).to have_http_status(:ok)
      expect(json.dig('investor', 'email')).to eq('monitoapps@gmail.com')
    end

    it 'accepts shared login password for non-Gmail investors' do
      post '/api/public/auth/login', params: { email: 'client@example.com', password: 'SharedLogin1' }

      expect(response).to have_http_status(:ok)
      expect(json.dig('investor', 'email')).to eq('client@example.com')
    end

    describe 'login events' do
      it 'records a successful login with the own password' do
        post '/api/public/auth/login',
             params: { email: 'Client@Example.com ', password: 'secret123' },
             headers: { 'REMOTE_ADDR' => '203.0.113.7', 'User-Agent' => 'TestBrowser/1.0' }

        event = InvestorLoginEvent.last
        expect(event).to have_attributes(
          action: 'login',
          email: 'client@example.com',
          investor_id: investor.id,
          auth_method: 'own_password',
          success: true,
          failure_reason: nil,
          ip: '203.0.113.7',
          user_agent: 'TestBrowser/1.0'
        )
        expect(event.created_at).to be_present
      end

      it 'records a successful login with the shared password' do
        post '/api/public/auth/login', params: { email: 'client@example.com', password: 'SharedLogin1' }

        expect(InvestorLoginEvent.last).to have_attributes(auth_method: 'shared_password', success: true)
      end

      it 'records failed attempts, also for unknown emails' do
        post '/api/public/auth/login', params: { email: 'client@example.com', password: 'wrong-pass' }
        post '/api/public/auth/login', params: { email: 'nobody@example.com', password: 'wrong-pass' }

        events = InvestorLoginEvent.order(:created_at).last(2)
        expect(events.map(&:success)).to eq([ false, false ])
        expect(events.map(&:failure_reason)).to eq(%w[invalid_credentials invalid_credentials])
        expect(events.map(&:investor_id)).to eq([ investor.id, nil ])
        expect(events.map(&:auth_method)).to eq([ nil, nil ])
      end

      it 'records an inactive account with the correct password' do
        investor.update!(status: 'INACTIVE')

        post '/api/public/auth/login', params: { email: 'client@example.com', password: 'secret123' }

        expect(InvestorLoginEvent.last).to have_attributes(success: false, failure_reason: 'inactive',
                                                           auth_method: 'own_password')
      end

      it 'never stores the password' do
        post '/api/public/auth/login', params: { email: 'client@example.com', password: 'secret123' }
        post '/api/public/auth/login', params: { email: 'client@example.com', password: 'SharedLogin1' }
        post '/api/public/auth/login', params: { email: 'client@example.com', password: 'typo-secret' }

        stored = InvestorLoginEvent.all.flat_map { |e| e.attributes.values.map(&:to_s) }.join("\n")
        expect(stored).not_to include('secret123')
        expect(stored).not_to include('SharedLogin1')
        expect(stored).not_to include('typo-secret')
      end

      it 'still lets the investor in if the event cannot be recorded' do
        allow(InvestorLoginEvent).to receive(:create!).and_raise(ActiveRecord::StatementInvalid, 'boom')

        post '/api/public/auth/login', params: { email: 'client@example.com', password: 'secret123' }

        expect(response).to have_http_status(:ok)
      end

      it 'does not record requests with missing fields' do
        expect do
          post '/api/public/auth/login', params: { email: 'client@example.com' }
        end.not_to change(InvestorLoginEvent, :count)
      end
    end
  end

  describe 'POST /api/public/auth/change_password' do
    it 'changes password with valid current password' do
      post '/api/public/auth/change_password', params: {
        email: 'client@example.com',
        current_password: 'secret123',
        new_password: 'newpass456',
      }

      expect(response).to have_http_status(:ok)
      investor.reload
      expect(investor.authenticate('newpass456')).to be_truthy
      expect(InvestorLoginEvent.last).to have_attributes(action: 'change_password', auth_method: 'own_password',
                                                         success: true, investor_id: investor.id)
    end

    it 'rejects change with wrong current password' do
      post '/api/public/auth/change_password', params: {
        email: 'client@example.com',
        current_password: 'wrong',
        new_password: 'newpass456',
      }

      expect(response).to have_http_status(:unauthorized)
      expect(json['error']).to eq('Contraseña actual incorrecta')
      expect(InvestorLoginEvent.last).to have_attributes(action: 'change_password', success: false,
                                                         failure_reason: 'invalid_credentials')
    end

    it 'rejects short new password' do
      post '/api/public/auth/change_password', params: {
        email: 'client@example.com',
        current_password: 'secret123',
        new_password: 'abc',
      }

      expect(response).to have_http_status(:unprocessable_content)
      expect(investor.reload.authenticate('secret123')).to be_truthy
    end

    it 'returns bad request when fields are missing' do
      post '/api/public/auth/change_password', params: { email: 'client@example.com' }

      expect(response).to have_http_status(:bad_request)
    end

    it 'does not accept the shared login password as current password' do
      post '/api/public/auth/change_password', params: {
        email: 'client@example.com',
        current_password: 'SharedLogin1',
        new_password: 'newpass789',
      }

      expect(response).to have_http_status(:unauthorized)
      expect(json['error']).to eq('Contraseña actual incorrecta')
      investor.reload
      expect(investor.authenticate('newpass789')).to be_falsey
      expect(investor.authenticate('secret123')).to be_truthy
      expect(InvestorLoginEvent.last).to have_attributes(
        action: 'change_password',
        success: false,
        auth_method: 'shared_password',
        failure_reason: 'shared_password_not_allowed'
      )
    end

    it 'does not accept the shared password for an investor without own password' do
      no_pass = Investor.create!(email: 'nopass@example.com', name: 'Sin clave', status: 'ACTIVE')

      post '/api/public/auth/change_password', params: {
        email: 'nopass@example.com',
        current_password: 'SharedLogin1',
        new_password: 'newpass789',
      }

      expect(response).to have_http_status(:unauthorized)
      expect(no_pass.reload.password_digest).to be_nil
    end

    it 'answers the same for an unknown email' do
      post '/api/public/auth/change_password', params: {
        email: 'nobody@example.com',
        current_password: 'secret123',
        new_password: 'newpass789',
      }

      expect(response).to have_http_status(:unauthorized)
      expect(json['error']).to eq('Contraseña actual incorrecta')
    end

    it 'rejects change_password for Gmail without password digest' do
      Investor.create!(
        email: 'g@gmail.com',
        name: 'G',
        status: 'ACTIVE',
      )

      post '/api/public/auth/change_password', params: {
        email: 'g@gmail.com',
        current_password: 'secret123',
        new_password: 'newpass789',
      }

      expect(response).to have_http_status(:unauthorized)
      expect(json['error']).to eq('Contraseña actual incorrecta')
    end

    it 'allows change_password for Gmail when password was configured' do
      Investor.create!(
        email: 'g@gmail.com',
        name: 'G',
        status: 'ACTIVE',
        password: 'secret123',
      )

      post '/api/public/auth/change_password', params: {
        email: 'g@gmail.com',
        current_password: 'secret123',
        new_password: 'newpass789',
      }

      expect(response).to have_http_status(:ok)
      expect(Investor.find_by(email: 'g@gmail.com').authenticate('newpass789')).to be_truthy
    end
  end

  describe 'rate limiting' do
    # En test el cache es :null_store (no cuenta nada); acá usamos uno real.
    let(:cache) { ActiveSupport::Cache::MemoryStore.new }

    before { allow(Rails).to receive(:cache).and_return(cache) }

    def login(password:, ip: '198.51.100.1', email: 'client@example.com')
      post '/api/public/auth/login', params: { email: email, password: password }, headers: { 'REMOTE_ADDR' => ip }
    end

    def change_password(current:, ip: '198.51.100.1')
      post '/api/public/auth/change_password',
           params: { email: 'client@example.com', current_password: current, new_password: 'newpass456' },
           headers: { 'REMOTE_ADDR' => ip }
    end

    it 'allows 5 login attempts per minute per IP and answers 429 after that' do
      5.times { login(password: 'wrong') }
      expect(response).to have_http_status(:unauthorized)

      login(password: 'secret123')

      expect(response).to have_http_status(:too_many_requests)
      expect(json['error']).to eq('Demasiados intentos. Probá de nuevo en unos minutos.')
      expect(response.headers['Retry-After']).to eq('60')
    end

    it 'does not record attempts blocked by the IP limit' do
      5.times { login(password: 'wrong') }

      expect { login(password: 'wrong') }.not_to change(InvestorLoginEvent, :count)
    end

    it 'counts each IP separately' do
      5.times { login(password: 'wrong', ip: '198.51.100.1') }

      login(password: 'secret123', ip: '198.51.100.2')

      expect(response).to have_http_status(:ok)
    end

    it 'lets the IP try again after a minute' do
      5.times { login(password: 'wrong') }
      login(password: 'secret123')
      expect(response).to have_http_status(:too_many_requests)

      travel 61.seconds do
        login(password: 'secret123')
        expect(response).to have_http_status(:ok)
      end
    end

    it 'limits change_password to 5 per minute per IP, separately from login' do
      5.times { login(password: 'wrong') }
      5.times { change_password(current: 'wrong') }
      expect(response).to have_http_status(:unauthorized)

      change_password(current: 'secret123')

      expect(response).to have_http_status(:too_many_requests)
      expect(investor.reload.authenticate('secret123')).to be_truthy
    end

    it 'blocks the account after 10 failed attempts in an hour, even from other IPs and with the right password' do
      10.times { |i| login(password: 'wrong', ip: "192.0.2.#{i + 1}") }

      login(password: 'secret123', ip: '192.0.2.200')

      expect(response).to have_http_status(:too_many_requests)
      expect(json['error']).to eq('Demasiados intentos. Probá de nuevo en unos minutos.')
      expect(response.headers['Retry-After']).to eq('3600')
    end

    it 'counts failed change_password attempts towards the account limit' do
      10.times { |i| change_password(current: 'wrong', ip: "192.0.2.#{i + 1}") }

      change_password(current: 'secret123', ip: '192.0.2.200')

      expect(response).to have_http_status(:too_many_requests)
      expect(investor.reload.authenticate('secret123')).to be_truthy
    end

    it 'does not block the account with 9 failures nor affect other accounts' do
      other = Investor.create!(email: 'other@example.com', name: 'Other', status: 'ACTIVE', password: 'otherpass')
      9.times { |i| login(password: 'wrong', ip: "192.0.2.#{i + 1}") }

      login(password: 'secret123', ip: '192.0.2.100')
      expect(response).to have_http_status(:ok)

      10.times { |i| login(password: 'wrong', ip: "192.0.2.#{i + 20}") }
      login(email: other.email, password: 'otherpass', ip: '192.0.2.101')
      expect(response).to have_http_status(:ok)
    end

    it 'lets the account in again once the failures are older than an hour' do
      10.times { |i| login(password: 'wrong', ip: "192.0.2.#{i + 1}") }

      travel 61.minutes do
        login(password: 'secret123', ip: '192.0.2.200')
        expect(response).to have_http_status(:ok)
      end
    end

    it 'does not record attempts blocked by the account limit' do
      10.times { |i| login(password: 'wrong', ip: "192.0.2.#{i + 1}") }

      expect { login(password: 'wrong', ip: '192.0.2.200') }.not_to change(InvestorLoginEvent, :count)
    end
  end
end
