# frozen_string_literal: true

require 'rails_helper'

# Federico, 10/12/2026: en la app del inversor todo lo que depende de la
# operativa del día se actualiza recién a las 19:00 (Argentina), sin importar
# a qué hora se cargue la operativa en el admin. El admin la ve al instante.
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

  def create_deposit(amount, at:)
    before = investor.portfolio.reload.current_balance
    PortfolioHistory.create!(
      investor: investor, event: 'DEPOSIT', amount: amount, previous_balance: before, new_balance: before + amount,
      status: 'COMPLETED', date: at,
    )
    PortfolioRecalculator.recalculate!(investor)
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

  # $10.000 since November; +1% on 9/12; Flor loads +2% for 10/12 at 17:00
  # and approves a $1.000 deposit at 17:30.
  shared_context 'operating result loaded at 17:00' do |stored_baseline:|
    before do
      travel_to(art('2026-11-02 12:00')) do
        Portfolio.create!(investor: investor, current_balance: 0, total_invested: 0)
        create_deposit(10_000, at: Time.current)
        if stored_baseline
          investor.portfolio.update!(
            strategy_return_all_usd: 0, strategy_return_all_percent: 0,
            strategy_return_ytd_usd: 0, strategy_return_ytd_percent: 0,
          )
        end
      end
      travel_to(art('2026-12-09 17:00')) { apply_operating_result(Date.new(2026, 12, 9), percent: 1) }
      travel_to(art('2026-12-10 17:00')) { apply_operating_result(Date.new(2026, 12, 10), percent: 2) }
      travel_to(art('2026-12-10 17:30')) { create_deposit(1_000, at: Time.current) }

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

      it 'shows capital and returns at the close of the previous day, with the deposit of today' do
        portfolio = portfolio_json

        expect(portfolio['currentBalance']).to eq(11_100.0)
        expect(portfolio['netContributedUSD']).to eq(11_000.0)
        expect(portfolio['monthReturnNetUSD']).to eq(100.0)
        expect(portfolio['monthReturnNetPercent']).to eq(1.0)
        expect(portfolio['strategyReturnAllNetUSD']).to eq(100.0)
        expect(portfolio['strategyReturnAllNetPercent']).to be_within(0.0001).of(1.0)
        expect(portfolio['strategyReturnYtdNetUSD']).to eq(100.0)
        expect(portfolio['strategyReturnYtdNetPercent']).to be_within(0.0001).of(1.0)
        expect(portfolio['strategyReturnAllUSD']).to eq(100.0)
        expect(portfolio['strategyReturnAllPercent']).to be_within(0.0001).of(1.0)
        expect(portfolio['strategyReturnYtdUSD']).to eq(100.0)
        expect(portfolio['accumulatedReturnUSD']).to eq(100.0)
      end

      it 'leaves the operating result of today out of the history and of the later balances' do
        history = history_json

        expect(operating_dates(history)).to eq([ '2026-12-09' ])
        deposit = history.find { |row| row['event'] == 'DEPOSIT' && row['amount'] == 1_000.0 }
        expect(deposit['previousBalance']).to eq(10_100.0)
        expect(deposit['newBalance']).to eq(11_100.0)
      end

      it 'does not list the strategy operation of today yet' do
        get '/api/public/v1/strategy_operations'

        dates = JSON.parse(response.body)['data'].map { |op| op['operationDate'] || op['date'] }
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

      it 'shows the operating result of today in capital and returns' do
        portfolio = portfolio_json

        expect(portfolio['currentBalance']).to eq(11_302.0)
        expect(portfolio['monthReturnNetUSD']).to eq(302.0)
        expect(portfolio['monthReturnNetPercent']).to eq(3.02)
        expect(portfolio['strategyReturnAllNetUSD']).to eq(302.0)
        expect(portfolio['strategyReturnAllNetPercent']).to be_within(0.0001).of(3.02)
        expect(portfolio['strategyReturnYtdNetUSD']).to eq(302.0)
        expect(portfolio['strategyReturnAllUSD']).to eq(302.0)
        expect(portfolio['accumulatedReturnUSD']).to eq(302.0)
      end

      it 'lists the operating result of today in the history' do
        history = history_json

        expect(operating_dates(history)).to contain_exactly('2026-12-09', '2026-12-10')
        deposit = history.find { |row| row['event'] == 'DEPOSIT' && row['amount'] == 1_000.0 }
        expect(deposit['newBalance']).to eq(11_302.0)
      end

      it 'lists the strategy operation of today' do
        get '/api/public/v1/strategy_operations'

        expect(JSON.parse(response.body)['data'].length).to eq(2)
      end
    end
  end

  context 'with returns from the TWR calculator (investor native to the platform)' do
    include_context 'operating result loaded at 17:00', stored_baseline: false
    it_behaves_like 'investor figures follow the 19:00 cutoff'
  end

  context 'with compounded returns stored in the portfolio' do
    include_context 'operating result loaded at 17:00', stored_baseline: true
    it_behaves_like 'investor figures follow the 19:00 cutoff'
  end
end
