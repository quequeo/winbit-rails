require 'rails_helper'

RSpec.describe 'Pausa de emergencia de retiros', type: :request do
  let(:superadmin) { User.create!(email: 'super@example.com', name: 'Super', role: 'SUPERADMIN') }
  let(:admin) { User.create!(email: 'admin@example.com', name: 'Admin', role: 'ADMIN') }
  let(:investor) { Investor.create!(email: 'inv@example.com', name: 'Inversor', status: 'ACTIVE') }
  let!(:portfolio) { Portfolio.create!(investor: investor, current_balance: 1000, total_invested: 1000) }

  def pause_withdrawals!
    WithdrawalsPause.change!(paused: true, reason: 'Revisión de seguridad', user: superadmin)
  end

  def json
    JSON.parse(response.body)
  end

  def pending_request(type)
    InvestorRequest.create!(
      investor: investor,
      request_type: type,
      amount: 100,
      method: 'USDT',
      status: 'PENDING',
      requested_at: Time.current
    )
  end

  describe 'crear solicitudes desde la app' do
    let(:withdrawal_params) do
      { email: investor.email, type: 'WITHDRAWAL', amount: 100, method: 'USDT', network: 'TRC20', walletAddress: 'T123' }
    end
    let(:deposit_params) do
      {
        email: investor.email, type: 'DEPOSIT', amount: 50, method: 'USDT', network: 'TRC20',
        transactionHash: '0xabc', attachmentUrl: 'data:image/png;base64,abc123'
      }
    end

    it 'no deja crear un retiro con la pausa prendida y explica por qué' do
      pause_withdrawals!

      expect {
        post '/api/public/requests', params: withdrawal_params, as: :json
      }.not_to change(InvestorRequest, :count)

      expect(response).to have_http_status(:locked)
      expect(json['code']).to eq('withdrawals_paused')
      expect(json['error']).to eq(WithdrawalsPause::INVESTOR_MESSAGE)
    end

    it 'tampoco deja corregir un retiro pendiente' do
      original = pending_request('WITHDRAWAL')
      pause_withdrawals!

      post '/api/public/requests', params: withdrawal_params.merge(replacesRequestId: original.id), as: :json

      expect(response).to have_http_status(:locked)
      expect(original.reload.status).to eq('PENDING')
    end

    it 'los depósitos siguen funcionando con la pausa prendida' do
      pause_withdrawals!

      expect {
        post '/api/public/requests', params: deposit_params, as: :json
      }.to change(InvestorRequest, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(json.dig('data', 'type')).to eq('DEPOSIT')
    end

    it 'con la pausa apagada el retiro se crea como siempre' do
      post '/api/public/requests', params: withdrawal_params, as: :json

      expect(response).to have_http_status(:created)
    end

    it 'después de reanudar se vuelve a poder pedir retiros' do
      pause_withdrawals!
      WithdrawalsPause.change!(paused: false, reason: 'Revisión terminada', user: superadmin)

      post '/api/public/requests', params: withdrawal_params, as: :json

      expect(response).to have_http_status(:created)
    end
  end

  describe 'GET /api/public/withdrawals/status' do
    it 'informa que los retiros están habilitados' do
      get '/api/public/v1/withdrawals/status'

      expect(response).to have_http_status(:ok)
      expect(json['data']).to eq('paused' => false, 'message' => nil)
    end

    it 'informa la pausa con el mensaje para el inversor, sin el motivo interno' do
      pause_withdrawals!

      get '/api/public/withdrawals/status'

      expect(json['data']['paused']).to be true
      expect(json['data']['message']).to eq(WithdrawalsPause::INVESTOR_MESSAGE)
      expect(response.body).not_to include('Revisión de seguridad')
      expect(response.body).not_to include(superadmin.email)
    end
  end

  describe 'aprobar desde el admin' do
    before { sign_in admin, scope: :user }

    it 'no deja aprobar un retiro pendiente con la pausa prendida' do
      req = pending_request('WITHDRAWAL')
      pause_withdrawals!

      post "/api/admin/requests/#{req.id}/approve"

      expect(response).to have_http_status(:locked)
      expect(json['code']).to eq('withdrawals_paused')
      expect(json['error']).to include('Los retiros están pausados')
      expect(req.reload.status).to eq('PENDING')
      expect(portfolio.reload.current_balance.to_f).to eq(1000.0)
      expect(PortfolioHistory.where(investor: investor)).to be_empty
    end

    it 'aprueba depósitos igual que siempre con la pausa prendida' do
      req = pending_request('DEPOSIT')
      pause_withdrawals!

      post "/api/admin/requests/#{req.id}/approve"

      expect(response).to have_http_status(:no_content)
      expect(req.reload.status).to eq('APPROVED')
      expect(portfolio.reload.current_balance.to_f).to eq(1100.0)
    end

    it 'aprueba el retiro después de reanudar' do
      req = pending_request('WITHDRAWAL')
      pause_withdrawals!
      WithdrawalsPause.change!(paused: false, reason: 'Revisión terminada', user: superadmin)

      post "/api/admin/requests/#{req.id}/approve"

      expect(response).to have_http_status(:no_content)
      expect(req.reload.status).to eq('APPROVED')
    end

    it 'no deja cargar un retiro ya aprobado' do
      pause_withdrawals!

      expect {
        post '/api/admin/requests', params: {
          investor_id: investor.id, request_type: 'WITHDRAWAL', method: 'USDT', amount: 100, status: 'APPROVED'
        }
      }.not_to change(InvestorRequest, :count)

      expect(response).to have_http_status(:locked)
      expect(json['code']).to eq('withdrawals_paused')
    end

    it 'deja cargar un retiro pendiente (no mueve plata)' do
      pause_withdrawals!

      post '/api/admin/requests', params: {
        investor_id: investor.id, request_type: 'WITHDRAWAL', method: 'USDT', amount: 100, status: 'PENDING'
      }

      expect(response).to have_http_status(:created)
    end

    it 'deja cargar un depósito ya aprobado' do
      pause_withdrawals!

      post '/api/admin/requests', params: {
        investor_id: investor.id, request_type: 'DEPOSIT', method: 'USDT', amount: 100, status: 'APPROVED'
      }

      expect(response).to have_http_status(:created)
    end
  end

  describe 'PATCH /api/admin/settings/withdrawals_pause' do
    before { ActionMailer::Base.deliveries.clear }

    context 'como Super Admin' do
      before { sign_in superadmin, scope: :user }

      it 'pausa los retiros, guarda quién y cuándo, y lo anota en el log' do
        freeze_time do
          patch '/api/admin/settings/withdrawals_pause', params: { paused: true, reason: 'Actividad rara' }, as: :json

          expect(response).to have_http_status(:ok)
          expect(json.dig('data', 'withdrawals_pause')).to eq(
            'paused' => true,
            'reason' => 'Actividad rara',
            'changed_at' => Time.current.iso8601,
            'changed_by' => superadmin.email
          )
        end

        expect(WithdrawalsPause.active?).to be true
        log = ActivityLog.last
        expect(log.action).to eq('pause_withdrawals')
        expect(log.user).to eq(superadmin)
        expect(log.metadata['reason']).to eq('Actividad rara')
      end

      it 'avisa por mail a contacto@ y a los Super Admins' do
        patch '/api/admin/settings/withdrawals_pause', params: { paused: true, reason: 'Actividad rara' }, as: :json

        mail = ActionMailer::Base.deliveries.last
        expect(mail.subject).to eq('[Winbit] Retiros pausados')
        expect(mail.to).to include('contacto@winbit.com.ar', superadmin.email)
        expect(mail.text_part.body.to_s).to include('Actividad rara')
      end

      it 'reanuda los retiros y lo anota en el log' do
        pause_withdrawals!

        patch '/api/admin/settings/withdrawals_pause', params: { paused: false, reason: 'Todo en orden' }, as: :json

        expect(response).to have_http_status(:ok)
        expect(WithdrawalsPause.active?).to be false
        expect(ActivityLog.last.action).to eq('resume_withdrawals')
        expect(ActionMailer::Base.deliveries.last.subject).to eq('[Winbit] Retiros reanudados')
      end

      it 'pide un motivo' do
        patch '/api/admin/settings/withdrawals_pause', params: { paused: true, reason: '   ' }, as: :json

        expect(response).to have_http_status(:unprocessable_content)
        expect(json['error']).to eq('Escribí el motivo del cambio')
        expect(WithdrawalsPause.active?).to be false
        expect(ActivityLog.where(action: 'pause_withdrawals')).to be_empty
      end

      it 'pide que se indique si se pausa o se reanuda' do
        patch '/api/admin/settings/withdrawals_pause', params: { reason: 'algo' }, as: :json

        expect(response).to have_http_status(:unprocessable_content)
      end

      it 'avisa si ya estaban pausados' do
        pause_withdrawals!

        patch '/api/admin/settings/withdrawals_pause', params: { paused: true, reason: 'otra vez' }, as: :json

        expect(response).to have_http_status(:unprocessable_content)
        expect(json['error']).to eq('Los retiros ya están pausados')
      end

      it 'aparece en GET /api/admin/settings' do
        pause_withdrawals!

        get '/api/admin/settings'

        expect(json.dig('data', 'withdrawals_pause', 'paused')).to be true
        expect(json.dig('data', 'withdrawals_pause', 'reason')).to eq('Revisión de seguridad')
      end
    end

    it 'un Admin común no puede cambiarlo' do
      sign_in admin, scope: :user

      patch '/api/admin/settings/withdrawals_pause', params: { paused: true, reason: 'Actividad rara' }, as: :json

      expect(response).to have_http_status(:forbidden)
      expect(WithdrawalsPause.active?).to be false
    end

    it 'un Admin común sí ve el estado' do
      pause_withdrawals!
      sign_in admin, scope: :user

      get '/api/admin/settings'

      expect(json.dig('data', 'withdrawals_pause', 'paused')).to be true
    end
  end
end
