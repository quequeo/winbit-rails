require 'rails_helper'

RSpec.describe 'Public Auth password reset', type: :request do
  let!(:investor) do
    Investor.create!(email: 'carla@example.com', name: 'carla test', status: 'ACTIVE', password: 'oldpass123')
  end

  before { ActionMailer::Base.deliveries.clear }

  def json
    JSON.parse(response.body)
  end

  def reset_token_from_mail
    body = ActionMailer::Base.deliveries.last.text_part.body.decoded
    CGI.unescape(body[%r{/reset-password\?token=(\S+)}, 1])
  end

  describe 'POST /api/public/v1/auth/password_reset' do
    it 'sends a one-time link to an active investor' do
      post '/api/public/v1/auth/password_reset', params: { email: 'Carla@Example.com' }

      expect(response).to have_http_status(:ok)
      expect(json['message']).to include('te enviamos un enlace')
      mail = ActionMailer::Base.deliveries.last
      expect(mail.to).to eq([ 'carla@example.com' ])
      expect(mail.subject).to eq('Winbit | Elegí una contraseña nueva')
      expect(reset_token_from_mail).to be_present
      expect(InvestorLoginEvent.last).to have_attributes(action: 'password_reset_request', success: true)
    end

    it 'answers the same for an unknown email and sends nothing' do
      post '/api/public/v1/auth/password_reset', params: { email: 'nobody@example.com' }

      expect(response).to have_http_status(:ok)
      expect(json['message']).to include('te enviamos un enlace')
      expect(ActionMailer::Base.deliveries).to be_empty
    end

    it 'sends nothing to an inactive investor' do
      investor.update!(status: 'INACTIVE')

      post '/api/public/v1/auth/password_reset', params: { email: 'carla@example.com' }

      expect(response).to have_http_status(:ok)
      expect(ActionMailer::Base.deliveries).to be_empty
    end

    it 'sends at most 3 mails per hour to the same email' do
      4.times { post '/api/public/v1/auth/password_reset', params: { email: 'carla@example.com' } }

      expect(response).to have_http_status(:ok)
      expect(ActionMailer::Base.deliveries.size).to eq(3)
    end

    it 'still answers 200 when the mail cannot be sent' do
      allow(InvestorMailer).to receive(:password_reset).and_raise(Net::SMTPFatalError.new('boom'))

      post '/api/public/v1/auth/password_reset', params: { email: 'carla@example.com' }

      expect(response).to have_http_status(:ok)
      expect(InvestorLoginEvent.last).to have_attributes(success: false, failure_reason: 'not_sent')
    end

    it 'requires an email' do
      post '/api/public/v1/auth/password_reset', params: { email: '' }

      expect(response).to have_http_status(:bad_request)
    end
  end

  describe 'POST /api/public/v1/auth/password_reset/confirm' do
    let(:token) do
      post '/api/public/v1/auth/password_reset', params: { email: 'carla@example.com' }
      reset_token_from_mail
    end

    it 'sets the new password and closes every session' do
      session_token = InvestorSession.issue!(investor: investor, auth_method: 'own_password').last

      post '/api/public/v1/auth/password_reset/confirm', params: { token: token, new_password: 'brandnew1' }

      expect(response).to have_http_status(:ok)
      expect(investor.reload.authenticate('brandnew1')).to be_truthy
      expect(investor.authenticate('oldpass123')).to be_falsey
      expect(InvestorLoginEvent.find_by(action: 'password_reset')).to have_attributes(success: true, investor_id: investor.id)

      get '/api/public/v1/investor/me', headers: { 'Authorization' => "Bearer #{session_token}" }
      expect(response).to have_http_status(:unauthorized)

      post '/api/public/v1/auth/login', params: { email: 'carla@example.com', password: 'brandnew1' }
      expect(response).to have_http_status(:ok)
    end

    it 'works only once' do
      post '/api/public/v1/auth/password_reset/confirm', params: { token: token, new_password: 'brandnew1' }
      expect(response).to have_http_status(:ok)

      post '/api/public/v1/auth/password_reset/confirm', params: { token: token, new_password: 'another22' }
      expect(response).to have_http_status(:unprocessable_content)
      expect(json['code']).to eq('invalid_reset_token')
      expect(investor.reload.authenticate('brandnew1')).to be_truthy
    end

    it 'expires after one hour' do
      link = token

      travel_to(61.minutes.from_now) do
        post '/api/public/v1/auth/password_reset/confirm', params: { token: link, new_password: 'brandnew1' }

        expect(response).to have_http_status(:unprocessable_content)
        expect(investor.reload.authenticate('oldpass123')).to be_truthy
      end
    end

    it 'stops working when the password was changed some other way' do
      link = token
      investor.update!(password: 'changedbyadmin')

      post '/api/public/v1/auth/password_reset/confirm', params: { token: link, new_password: 'brandnew1' }

      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'gives a password to an account that did not have one' do
      investor.update_columns(password_digest: nil)

      post '/api/public/v1/auth/password_reset/confirm', params: { token: token, new_password: 'firstpass1' }

      expect(response).to have_http_status(:ok)
      expect(investor.reload.authenticate('firstpass1')).to be_truthy
    end

    it 'rejects a made-up token' do
      post '/api/public/v1/auth/password_reset/confirm', params: { token: 'made-up', new_password: 'brandnew1' }

      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'rejects a short password' do
      post '/api/public/v1/auth/password_reset/confirm', params: { token: token, new_password: '123' }

      expect(response).to have_http_status(:unprocessable_content)
      expect(investor.reload.authenticate('oldpass123')).to be_truthy
    end

    it 'rejects missing data' do
      post '/api/public/v1/auth/password_reset/confirm', params: { token: '' }

      expect(response).to have_http_status(:bad_request)
    end

    it 'rejects the link of an investor that was deactivated' do
      link = token
      investor.update!(status: 'INACTIVE')

      post '/api/public/v1/auth/password_reset/confirm', params: { token: link, new_password: 'brandnew1' }

      expect(response).to have_http_status(:unprocessable_content)
    end
  end
end
