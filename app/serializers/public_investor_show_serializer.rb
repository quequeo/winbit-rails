class PublicInvestorShowSerializer
  def initialize(investor:, formatted_name:, ytd_return:, all_return:, visible_until: nil, now: Time.current)
    @investor = investor
    @formatted_name = formatted_name
    @ytd_return = ytd_return
    @all_return = all_return
    @visible_until = visible_until
    @now = now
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

  attr_reader :investor, :formatted_name, :ytd_return, :all_return, :visible_until, :now

  # Stored figures come from the payload, already without what happened after
  # visible_until (the last 19:00 publication, see InvestorPublication).
  def portfolio_payload
    payload = InvestorPortfolioDashboardPayload.build(investor: investor, visible_until: visible_until)
    return nil unless payload

    p = investor.portfolio
    payload.merge(
      strategyReturnYtdUSD: p.strategy_return_ytd_usd.nil? ? ytd_return.pnl_usd : payload[:strategyReturnYtdUSD],
      strategyReturnYtdPercent: p.strategy_return_ytd_percent.nil? ? ytd_return.twr_percent : payload[:strategyReturnYtdPercent],
      strategyReturnYtdFrom: ytd_return.effective_start_at&.to_date&.strftime('%Y-%m-%d'),
      strategyReturnAllUSD: p.strategy_return_all_usd.nil? ? all_return.pnl_usd : payload[:strategyReturnAllUSD],
      strategyReturnAllPercent: p.strategy_return_all_percent.nil? ? all_return.twr_percent : payload[:strategyReturnAllPercent],
      strategyReturnAllFrom: all_return.effective_start_at&.to_date&.strftime('%Y-%m-%d'),
      availableToWithdrawUSD: InvestorPublication.withdrawable_usd(investor: investor, now: now).to_f,
      publishedAt: visible_until,
      nextUpdateAt: InvestorPublication.next_publication_at(now),
    )
  end
end
