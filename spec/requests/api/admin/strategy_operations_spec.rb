require 'rails_helper'

RSpec.describe 'Admin strategy operations', type: :request do
  let!(:admin) do
    User.create!(email: 'admin@test.com', name: 'Admin', role: 'SUPERADMIN', provider: 'google_oauth2', uid: '1')
  end

  before { login_as(admin, scope: :user) }

  after { logout(:user) }

  describe 'GET /api/admin/v1/strategy_operations' do
    it 'returns operations list' do
      StrategyOperation.create!(
        operation_date: Date.new(2026, 5, 4),
        asset: 'MNQ',
        result_label: 'POSITIVO',
        opened_at: '12:08',
        closed_at: '12:10',
        created_by: admin,
        source: 'manual',
      )

      get '/api/admin/v1/strategy_operations'

      expect(response).to have_http_status(:ok)
      json = JSON.parse(response.body)
      expect(json['data'].length).to eq(1)
      expect(json['data'].first['asset']).to eq('MNQ')
    end
  end

  describe 'POST /api/admin/v1/strategy_operations' do
    it 'creates a manual operation' do
      post '/api/admin/v1/strategy_operations',
           params: {
             operation_date: '2026-05-04',
             asset: 'MES',
             direction: 'LONG',
             result_label: 'POSITIVO',
           },
           as: :json

      expect(response).to have_http_status(:created)
      json = JSON.parse(response.body)
      expect(json.dig('data', 'asset')).to eq('MES')
      expect(json.dig('data', 'source')).to eq('manual')
    end
  end

  describe 'PATCH /api/admin/v1/strategy_operations/:id/notes' do
    let!(:operation) do
      StrategyOperation.create!(
        operation_date: Date.new(2026, 12, 11),
        asset: 'MNQ',
        direction: 'SHORT',
        result_label: 'NEGATIVO',
        result_usd: -2900,
        ratio: 1.1,
        opened_at: '12:08',
        closed_at: '12:30',
        created_by: admin,
        source: 'manual',
      )
    end

    it 'changes only the notes and logs the edit' do
      patch "/api/admin/v1/strategy_operations/#{operation.id}/notes",
            params: { notes: '  3 minutos: entrada en la misma temporalidad que la zona.  ', asset: 'MES', result_usd: 100 },
            as: :json

      expect(response).to have_http_status(:ok)
      operation.reload
      expect(operation.notes).to eq('3 minutos: entrada en la misma temporalidad que la zona.')
      expect(operation.asset).to eq('MNQ')
      expect(operation.result_usd.to_f).to eq(-2900.0)
      expect(operation.result_label).to eq('NEGATIVO')
      expect(JSON.parse(response.body).dig('data', 'notes')).to eq(operation.notes)
      expect(ActivityLog.last.action).to eq('edit_operation_notes')
    end

    it 'clears the notes when sent blank' do
      operation.update!(notes: 'vieja')

      patch "/api/admin/v1/strategy_operations/#{operation.id}/notes", params: { notes: '   ' }, as: :json

      expect(response).to have_http_status(:ok)
      expect(operation.reload.notes).to be_nil
    end

    it 'does not touch the daily operating result or the portfolios' do
      expect {
        patch "/api/admin/v1/strategy_operations/#{operation.id}/notes", params: { notes: 'nueva' }, as: :json
      }.not_to change { [DailyOperatingResult.count, PortfolioHistory.count, Portfolio.pluck(:current_balance)] }
    end

    it 'requires the notes field' do
      patch "/api/admin/v1/strategy_operations/#{operation.id}/notes", params: {}, as: :json

      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'returns 404 for an unknown operation' do
      patch '/api/admin/v1/strategy_operations/00000000-0000-0000-0000-000000000000/notes',
            params: { notes: 'x' },
            as: :json

      expect(response).to have_http_status(:not_found)
    end
  end
end
