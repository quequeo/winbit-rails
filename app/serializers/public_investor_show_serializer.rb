class PublicInvestorShowSerializer
  def initialize(investor:, formatted_name:, ytd_return:, all_return:, operating_cutoff: nil)
    @investor = investor
    @formatted_name = formatted_name
    @ytd_return = ytd_return
    @all_return = all_return
    @operating_cutoff = operating_cutoff
  end

  def as_json(*)
    {
      investor: {
        email: investor.email,
        name: formatted_name
      },
      portfolio: portfolio_payload
    }
  end

  private

  attr_reader :investor, :formatted_name, :ytd_return, :all_return, :operating_cutoff

  # Stored figures come from the payload, already without the operating
  # results not yet published to the investor (operating_cutoff).
  def portfolio_payload
    payload = InvestorPortfolioDashboardPayload.build(investor: investor, operating_cutoff: operating_cutoff)
    return nil unless payload

    p = investor.portfolio
    payload.merge(
      strategyReturnYtdUSD: p.strategy_return_ytd_usd.nil? ? ytd_return.pnl_usd : payload[:strategyReturnYtdUSD],
      strategyReturnYtdPercent: p.strategy_return_ytd_percent.nil? ? ytd_return.twr_percent : payload[:strategyReturnYtdPercent],
      strategyReturnYtdFrom: ytd_return.effective_start_at&.to_date&.strftime('%Y-%m-%d'),
      strategyReturnAllUSD: p.strategy_return_all_usd.nil? ? all_return.pnl_usd : payload[:strategyReturnAllUSD],
      strategyReturnAllPercent: p.strategy_return_all_percent.nil? ? all_return.twr_percent : payload[:strategyReturnAllPercent],
      strategyReturnAllFrom: all_return.effective_start_at&.to_date&.strftime('%Y-%m-%d'),
    )
  end
end
