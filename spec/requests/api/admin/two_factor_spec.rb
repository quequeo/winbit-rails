require 'rails_helper'

RSpec.describe 'Admin two-factor verification', type: :request, two_factor: true do
  let!(:admin) { User.create!(email: 'admin@test.com', name: 'Admin', role: 'ADMIN', provider: 'google_oauth2', uid: 'g-1') }
  let!(:superadmin) { User.create!(email: 'super@test.com', name: 'Super', role: 'SUPERADMIN', provider: 'google_oauth2', uid: 'g-2') }

  def json
    JSON.parse(response.body)
  end

  def enroll!(user)
    secret = user.begin_two_factor_setup!
    _result, codes = user.enable_two_factor!(ROTP::TOTP.new(secret).now)
    [secret, codes]
  end

  # login_as vale para un solo pedido en esta app (Warden corre antes que la cookie
  # de sesión), así que se repite en cada uno; la verificación sí queda en la cookie.
  def api(verb, path, **opts)
    login_as(@signed_in, scope: :user) if @signed_in
    send(verb, path, **opts)
  end

  def code_for(secret, at: Time.current)
    ROTP::TOTP.new(secret).at(at)
  end

  after { logout(:user) }

  describe 'gate on the admin API' do
    it 'asks an admin without the app to set it up first' do
      @signed_in = admin
      api :get, '/api/admin/dashboard'

      expect(response).to have_http_status(:forbidden)
      expect(json).to include('code' => 'two_factor_required', 'setupRequired' => true)
    end

    it 'asks an enrolled admin for the code' do
      enroll!(admin)
      @signed_in = admin
      api :get, '/api/admin/session'

      expect(response).to have_http_status(:forbidden)
      expect(json).to include('code' => 'two_factor_required', 'setupRequired' => false)
    end

    it 'is behind the Devise login' do
      api :get, '/api/admin/two_factor'

      expect(response).to have_http_status(:unauthorized)
    end

    it 'lets the admin in after a valid code and keeps the session verified' do
      secret, = enroll!(admin)
      @signed_in = admin

      travel 1.minute do
        api :post, '/api/admin/two_factor/verify', params: { code: code_for(secret) }
        expect(response).to have_http_status(:ok)
        expect(json['data']).to include('verified' => true, 'usedBackupCode' => false)

        api :get, '/api/admin/session'
        expect(response).to have_http_status(:ok)
        api :get, '/api/admin/v1/session'
        expect(response).to have_http_status(:ok)
      end
    end

    it 'asks again after 12 hours' do
      secret, = enroll!(admin)
      @signed_in = admin
      travel 1.minute
      api :post, '/api/admin/two_factor/verify', params: { code: code_for(secret) }
      expect(response).to have_http_status(:ok)

      travel AdminTwoFactorGate::VERIFIED_FOR + 1.minute
      api :get, '/api/admin/session'
      expect(response).to have_http_status(:forbidden)
    ensure
      travel_back
    end

    it 'asks again after a Super Admin resets the verification' do
      secret, = enroll!(admin)
      @signed_in = admin
      travel 1.minute
      api :post, '/api/admin/two_factor/verify', params: { code: code_for(secret) }
      expect(response).to have_http_status(:ok)

      admin.reload.reset_two_factor!
      api :get, '/api/admin/session'
      expect(response).to have_http_status(:forbidden)
      expect(json['setupRequired']).to be true
    ensure
      travel_back
    end

    it 'does not carry the verification over to another admin in the same browser' do
      secret, = enroll!(admin)
      enroll!(superadmin)
      @signed_in = admin
      travel 1.minute
      api :post, '/api/admin/two_factor/verify', params: { code: code_for(secret) }
      expect(response).to have_http_status(:ok)

      @signed_in = superadmin
      api :get, '/api/admin/session'
      expect(response).to have_http_status(:forbidden)
    ensure
      travel_back
    end

    it 'asks again after signing out and in' do
      secret, = enroll!(admin)
      @signed_in = admin
      travel 1.minute
      api :post, '/api/admin/two_factor/verify', params: { code: code_for(secret) }
      expect(response).to have_http_status(:ok)

      api :delete, '/users/sign_out'
      @signed_in = admin
      api :get, '/api/admin/session'
      expect(response).to have_http_status(:forbidden)
    ensure
      travel_back
    end
  end

  describe 'enrollment' do
    before { @signed_in = admin }

    it 'reports the status' do
      api :get, '/api/admin/two_factor'

      expect(response).to have_http_status(:ok)
      expect(json['data']).to include('enabled' => false, 'setupRequired' => true, 'verified' => false, 'email' => 'admin@test.com')
    end

    it 'gives a QR code and activates with the first code, returning 10 backup codes once' do
      api :post, '/api/admin/two_factor/setup'
      expect(response).to have_http_status(:ok)
      data = json['data']
      expect(data['otpauthUri']).to start_with('otpauth://totp/Winbit%20Admin:admin%40test.com')
      expect(data['qrSvg']).to include('<svg')
      expect(admin.reload.otp_secret_ciphertext).not_to include(data['secret'])

      api :post, '/api/admin/two_factor/enable', params: { code: ROTP::TOTP.new(data['secret']).now }
      expect(response).to have_http_status(:ok)
      codes = json['data']['backupCodes']
      expect(codes.size).to eq(10)
      expect(codes).to all(match(/\A[a-z0-9]{4}-[a-z0-9]{4}\z/))
      expect(admin.reload.two_factor_enabled?).to be true
      expect(admin.otp_backup_code_digests.join).not_to include(codes.first.delete('-'))
      expect(ActivityLog.find_by(action: 'enable_admin_two_factor', user: admin)).to be_present

      api :get, '/api/admin/session'
      expect(response).to have_http_status(:ok)
    end

    it 'sends the admin an email when it is activated' do
      api :post, '/api/admin/two_factor/setup'
      secret = json['data']['secret']

      expect {
        api :post, '/api/admin/two_factor/enable', params: { code: ROTP::TOTP.new(secret).now }
      }.to change { ActionMailer::Base.deliveries.size }.by(1)
      expect(ActionMailer::Base.deliveries.last.to).to eq(['admin@test.com'])
    end

    it 'rejects a wrong first code' do
      api :post, '/api/admin/two_factor/setup'
      api :post, '/api/admin/two_factor/enable', params: { code: '000000' }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json['code']).to eq('invalid_two_factor_code')
      expect(admin.reload.two_factor_enabled?).to be false
    end

    it 'asks for the QR first' do
      api :post, '/api/admin/two_factor/enable', params: { code: '123456' }

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'does not let anyone replace an active app without a reset' do
      enroll!(admin)

      api :post, '/api/admin/two_factor/setup'
      expect(response).to have_http_status(:conflict)
      api :post, '/api/admin/two_factor/enable', params: { code: '123456' }
      expect(response).to have_http_status(:conflict)
    end

    it 'asks to set it up before verifying' do
      api :post, '/api/admin/two_factor/verify', params: { code: '123456' }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json['code']).to eq('two_factor_setup_required')
    end
  end

  describe 'verification' do
    let!(:enrollment) { enroll!(admin) }
    let(:secret) { enrollment.first }
    let(:backup_codes) { enrollment.last }

    before do
      @signed_in = admin
      travel 1.minute
    end

    after { travel_back }

    it 'does not accept the same code twice' do
      code = code_for(secret)
      api :post, '/api/admin/two_factor/verify', params: { code: code }
      expect(response).to have_http_status(:ok)

      api :delete, '/users/sign_out'
      @signed_in = admin
      api :post, '/api/admin/two_factor/verify', params: { code: code }
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'accepts a code from 30 seconds ago (clock drift)' do
      api :post, '/api/admin/two_factor/verify', params: { code: code_for(secret, at: 30.seconds.ago) }

      expect(response).to have_http_status(:ok)
    end

    it 'accepts a backup code only once and warns by email' do
      expect {
        api :post, '/api/admin/two_factor/verify', params: { backup_code: backup_codes.first.upcase }
      }.to change { ActionMailer::Base.deliveries.size }.by(1)
      expect(response).to have_http_status(:ok)
      expect(json['data']).to include('usedBackupCode' => true, 'backupCodesRemaining' => 9)
      expect(ActivityLog.find_by(action: 'use_admin_backup_code', user: admin)).to be_present

      api :delete, '/users/sign_out'
      @signed_in = admin
      api :post, '/api/admin/two_factor/verify', params: { backup_code: backup_codes.first }
      expect(response).to have_http_status(:unprocessable_entity)
      expect(json['error']).to include('respaldo')
    end

    it 'locks the account for 15 minutes after 5 wrong codes, even with the right one' do
      4.times do
        api :post, '/api/admin/two_factor/verify', params: { code: '000000' }
        expect(response).to have_http_status(:unprocessable_entity)
      end
      api :post, '/api/admin/two_factor/verify', params: { code: '000000' }
      expect(response).to have_http_status(:too_many_requests)
      expect(response.headers['Retry-After']).to eq(15.minutes.to_i.to_s)

      api :post, '/api/admin/two_factor/verify', params: { code: code_for(secret) }
      expect(response).to have_http_status(:too_many_requests)

      travel 16.minutes
      api :post, '/api/admin/two_factor/verify', params: { code: code_for(secret) }
      expect(response).to have_http_status(:ok)
    end

    it 'counts wrong backup codes towards the lock' do
      5.times { api :post, '/api/admin/two_factor/verify', params: { backup_code: 'zzzz-zzzz' } }

      expect(response).to have_http_status(:too_many_requests)
      expect(admin.reload.two_factor_locked?).to be true
    end

    it 'regenerates backup codes with a fresh code once verified' do
      api :post, '/api/admin/two_factor/backup_codes', params: { code: code_for(secret) }
      expect(response).to have_http_status(:forbidden)

      api :post, '/api/admin/two_factor/verify', params: { code: code_for(secret) }
      travel 31.seconds
      api :post, '/api/admin/two_factor/backup_codes', params: { code: code_for(secret) }

      expect(response).to have_http_status(:ok)
      new_codes = json['data']['backupCodes']
      expect(new_codes.size).to eq(10)
      expect(new_codes & backup_codes).to be_empty
      expect(admin.reload.authenticate_two_factor(backup_code: backup_codes.first)).to eq(:invalid)
    end
  end

  describe 'POST /api/admin/admins/:id/reset_two_factor' do
    before do
      enroll!(admin)
      secret, = enroll!(superadmin)
      @signed_in = superadmin
      travel 1.minute
      api :post, '/api/admin/two_factor/verify', params: { code: code_for(secret) }
    end

    after { travel_back }

    it 'lets a Super Admin reset another admin and emails that admin' do
      expect {
        api :post, "/api/admin/admins/#{admin.id}/reset_two_factor"
      }.to change { ActionMailer::Base.deliveries.size }.by(1)

      expect(response).to have_http_status(:no_content)
      expect(admin.reload.two_factor_enabled?).to be false
      expect(admin.otp_backup_code_digests).to eq([])
      expect(ActivityLog.find_by(action: 'reset_admin_two_factor', target: admin)).to be_present
      expect(ActionMailer::Base.deliveries.last.to).to eq(['admin@test.com'])
    end

    it 'does not let a Super Admin reset their own' do
      api :post, "/api/admin/admins/#{superadmin.id}/reset_two_factor"

      expect(response).to have_http_status(:forbidden)
      expect(superadmin.reload.two_factor_enabled?).to be true
    end

    it 'shows who has it active in the admins list' do
      api :get, '/api/admin/admins'

      enabled = json['data'].to_h { |a| [a['email'], a['two_factor_enabled']] }
      expect(enabled).to eq('admin@test.com' => true, 'super@test.com' => true)
    end
  end

  it 'only lets Super Admins reset it' do
    secret, = enroll!(admin)
    @signed_in = admin
    travel 1.minute
    api :post, '/api/admin/two_factor/verify', params: { code: code_for(secret) }

    api :post, "/api/admin/admins/#{superadmin.id}/reset_two_factor"
    expect(response).to have_http_status(:forbidden)
  ensure
    travel_back
  end
end
