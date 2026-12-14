# frozen_string_literal: true

require 'rails_helper'

# Federico, 10 y 11/12/2026: la app del inversor se actualiza una sola vez por
# día, a las 19:00 (Argentina), con todo junto: operativa, ingresos, retiros y
# comisiones. Antes de esa hora ve el capital y el historial de ayer a las
# 19:00. El admin ve todo al instante.
RSpec.describe 'Investor app: everything updates at 19:00', type: :request do
  let(:admin) { User.create!(email: 'admin-corte19@test.com', name: 'Admin', role: 'SUPERADMIN') }
  let(:investor) { Investor.create!(email: 'corte19@test.com', name: 'ana corte', status: 'ACTIVE') }

  def art(str)
    InvestorPublication::ZONE.parse(str)
  end

  def apply_operating_result(date, percent:)
    applicator = DailyOperatingResultApplicator.new(date: date, percent: percent, applied_by: admin)
    expect(applicator.apply).to be(true), applicator.errors.inspect
  end

  def create_movement(event, amount, at:)
    before = investor.portfolio.reload.current_balance
    after = event == 'WITHDRAWAL' ? before - amount : before + amount
    PortfolioHistory.create!(
      investor: investor, event: event, amount: amount, previous_balance: before, new_balance: after,
      status: 'COMPLETED', date: at,
    )
    PortfolioRecalculator.recalculate!(investor)
  end

  def approved_request(type, amount, at:)
    InvestorRequest.create!(
      investor: investor, request_type: type, amount: amount, method: 'USDT', network: 'TRC20',
      status: 'APPROVED', requested_at: at - 1.hour, processed_at: at,
    )
    create_movement(type, amount, at: at)
  end

  def portfolio_json
    get "/api/public/investor/#{CGI.escape(investor.email)}"
    expect(response).to have_http_status(:ok)
    JSON.parse(response.body).dig('data', 'portfolio')
  end

  def history_json
    get "/api/public/investor/#{CGI.escape(investor.email)}/history"
    expect(response).to have_http_status(:ok)
    JSON.parse(response.body)['data']
  end

  def operating_dates(history)
    history.select { |row| row['event'] == 'OPERATING_RESULT' }.map { |row| row['date'].to_date.to_s }
  end

  # $10.000 since November and +1% on 9/12.
  def set_up_investor(stored_baseline: false)
    travel_to(art('2026-11-02 12:00')) do
      Portfolio.create!(investor: investor, current_balance: 0, total_invested: 0)
      create_movement('DEPOSIT', 10_000, at: Time.current)
      if stored_baseline
        investor.portfolio.update!(
          strategy_return_all_usd: 0, strategy_return_all_percent: 0,
          strategy_return_ytd_usd: 0, strategy_return_ytd_percent: 0,
        )
      end
    end
    travel_to(art('2026-12-09 17:00')) { apply_operating_result(Date.new(2026, 12, 9), percent: 1) }
  end

  # On 10/12 Flor loads +2% at 17:00 and approves a $1.000 deposit at 17:30.
  shared_context 'day loaded before 19:00' do |stored_baseline:|
    before do
      set_up_investor(stored_baseline: stored_baseline)
      travel_to(art('2026-12-10 17:00')) { apply_operating_result(Date.new(2026, 12, 10), percent: 2) }
      travel_to(art('2026-12-10 17:30')) { approved_request('DEPOSIT', 1_000, at: Time.current) }

      [ Date.new(2026, 12, 9), Date.new(2026, 12, 10) ].each do |day|
        StrategyOperation.create!(
          operation_date: day, asset: 'MNQ', direction: 'LONG', ratio: 1.0, created_by: admin, source: 'manual',
        )
      end
    end
  end

  shared_examples 'investor figures follow the 19:00 cutoff' do
    context 'before 19:00 (18:30)' do
      before { travel_to(art('2026-12-10 18:30')) }

      it 'shows capital and returns exactly as yesterday at 19:00' do
        portfolio = portfolio_json

        expect(portfolio['currentBalance']).to eq(10_100.0)
        expect(portfolio['totalInvested']).to eq(10_000.0)
        expect(portfolio['netContributedUSD']).to eq(10_000.0)
        expect(portfolio['monthReturnNetUSD']).to eq(100.0)
        expect(portfolio['monthReturnNetPercent']).to eq(1.0)
        expect(portfolio['strategyReturnAllNetUSD']).to eq(100.0)
        expect(portfolio['strategyReturnAllNetPercent']).to be_within(0.0001).of(1.0)
        expect(portfolio['strategyReturnYtdNetUSD']).to eq(100.0)
        expect(portfolio['strategyReturnYtdNetPercent']).to be_within(0.0001).of(1.0)
        expect(portfolio['strategyReturnAllUSD']).to eq(100.0)
        expect(portfolio['strategyReturnAllPercent']).to be_within(0.0001).of(1.0)
        expect(portfolio['accumulatedReturnUSD']).to eq(100.0)
        expect(portfolio['availableToWithdrawUSD']).to eq(10_100.0)
        expect(Time.zone.parse(portfolio['nextUpdateAt'])).to eq(art('2026-12-10 19:00'))
      end

      it 'leaves the movements of today out of the history and shows the approval for 19:00' do
        history = history_json

        expect(operating_dates(history)).to eq([ '2026-12-09' ])
        expect(history.select { |row| row['event'] == 'DEPOSIT' && row['status'] == 'COMPLETED' }.map { |r| r['amount'] })
          .to eq([ 10_000.0 ])
        approval = history.find { |row| row['status'] == 'APPROVED' }
        expect(approval).to include('event' => 'DEPOSIT', 'amount' => 1_000.0)
        expect(Time.zone.parse(approval['reflectsAt'])).to eq(art('2026-12-10 19:00'))
      end

      it 'does not list the strategy operation of today yet' do
        get '/api/public/v1/strategy_operations'

        dates = JSON.parse(response.body)['data'].map { |op| op['operationDate'] }
        expect(dates).to eq([ '2026-12-09' ])
      end

      it 'still shows everything to the admin' do
        portfolio = AdminInvestorSerializer.new(investor.reload).as_json[:portfolio]

        expect(portfolio[:currentBalance]).to eq(11_302.0)
        expect(portfolio[:monthReturnNetUSD]).to eq(302.0)
        expect(portfolio[:strategyReturnAllNetUSD]).to eq(302.0)
      end
    end

    context 'from 19:00 (19:05)' do
      before { travel_to(art('2026-12-10 19:05')) }

      it 'shows everything of today at once' do
        portfolio = portfolio_json

        expect(portfolio['currentBalance']).to eq(11_302.0)
        expect(portfolio['totalInvested']).to eq(11_000.0)
        expect(portfolio['netContributedUSD']).to eq(11_000.0)
        expect(portfolio['monthReturnNetUSD']).to eq(302.0)
        expect(portfolio['monthReturnNetPercent']).to eq(3.02)
        expect(portfolio['strategyReturnAllNetUSD']).to eq(302.0)
        expect(portfolio['strategyReturnAllNetPercent']).to be_within(0.0001).of(3.02)
        expect(portfolio['strategyReturnYtdNetUSD']).to eq(302.0)
        expect(portfolio['strategyReturnAllUSD']).to eq(302.0)
        expect(portfolio['accumulatedReturnUSD']).to eq(302.0)
        expect(portfolio['availableToWithdrawUSD']).to eq(11_302.0)
      end

      it 'lists the movements of today in the history' do
        history = history_json

        expect(operating_dates(history)).to contain_exactly('2026-12-09', '2026-12-10')
        deposit = history.find { |row| row['event'] == 'DEPOSIT' && row['amount'] == 1_000.0 }
        expect(deposit).to include('status' => 'COMPLETED', 'newBalance' => 11_302.0)
        expect(history.none? { |row| row['status'] == 'APPROVED' }).to be(true)
      end

      it 'lists the strategy operation of today' do
        get '/api/public/v1/strategy_operations'

        expect(JSON.parse(response.body)['data'].length).to eq(2)
      end
    end
  end

  context 'with returns from the TWR calculator (investor native to the platform)' do
    include_context 'day loaded before 19:00', stored_baseline: false
    it_behaves_like 'investor figures follow the 19:00 cutoff'
  end

  context 'with compounded returns stored in the portfolio' do
    include_context 'day loaded before 19:00', stored_baseline: true
    it_behaves_like 'investor figures follow the 19:00 cutoff'
  end

  describe 'capital available to withdraw before 19:00' do
    before { set_up_investor }

    def request_withdrawal(amount)
      post '/api/public/requests',
           params: { email: investor.email, type: 'WITHDRAWAL', amount: amount, method: 'USDT', network: 'TRC20' },
           as: :json
    end

    def fee_preview(amount)
      get "/api/public/investor/#{CGI.escape(investor.email)}/withdrawal_fee_preview?amount=#{amount}"
    end

    it 'is the published capital on a positive day (10.100, not the real 10.302)' do
      travel_to(art('2026-12-10 17:00')) { apply_operating_result(Date.new(2026, 12, 10), percent: 2) }
      travel_to(art('2026-12-10 18:30'))

      expect(portfolio_json['availableToWithdrawUSD']).to eq(10_100.0)
      request_withdrawal(10_100.01)
      expect(response).to have_http_status(:bad_request)
      expect(JSON.parse(response.body)['error']).to eq('Insufficient balance')
      fee_preview(10_100.01)
      expect(response).to have_http_status(:unprocessable_content)
      request_withdrawal(10_100)
      expect(response).to have_http_status(:created)
    end

    it 'is the real capital on a negative day (9.898, not the published 10.100)' do
      travel_to(art('2026-12-10 17:00')) { apply_operating_result(Date.new(2026, 12, 10), percent: -2) }
      travel_to(art('2026-12-10 18:30'))

      expect(portfolio_json['currentBalance']).to eq(10_100.0)
      expect(portfolio_json['availableToWithdrawUSD']).to eq(9_898.0)
      request_withdrawal(9_898.01)
      expect(response).to have_http_status(:bad_request)
      request_withdrawal(9_898)
      expect(response).to have_http_status(:created)
    end

    it 'takes out the withdrawals approved today and the pending ones' do
      travel_to(art('2026-12-10 17:00')) { apply_operating_result(Date.new(2026, 12, 10), percent: 2) }
      travel_to(art('2026-12-10 17:30')) { approved_request('WITHDRAWAL', 1_000, at: Time.current) }
      travel_to(art('2026-12-10 18:30'))
      request_withdrawal(600)
      expect(response).to have_http_status(:created)

      portfolio = portfolio_json
      expect(portfolio['currentBalance']).to eq(10_100.0)
      expect(portfolio['availableToWithdrawUSD']).to eq(8_500.0)
      request_withdrawal(8_500.01)
      expect(response).to have_http_status(:bad_request)
    end

    it 'frees the amount of the pending request being corrected' do
      travel_to(art('2026-12-10 18:30'))
      request_withdrawal(10_000)
      pending_id = JSON.parse(response.body).dig('data', 'id')

      fee_preview(10_100)
      expect(response).to have_http_status(:unprocessable_content)
      get "/api/public/investor/#{CGI.escape(investor.email)}/withdrawal_fee_preview?amount=10100&replacesRequestId=#{pending_id}"
      expect(response).to have_http_status(:ok)
    end
  end
end
