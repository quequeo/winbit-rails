# frozen_string_literal: true

require 'bigdecimal'

class MonthlyReportBuilder
  SPREADSHEET_LAST_MONTH = Date.new(2026, 4, 1)
  POST_GENESIS_FLOW_START = Time.zone.local(2026, 5, 4).beginning_of_day

  MONTH_ABBREVIATIONS = %w[Ene Feb Mar Abr May Jun Jul Ago Sep Oct Nov Dic].freeze

  # operating_cutoff: solo para lo que ve el inversor (ver InvestorPublication).
  # Las operativas posteriores a ese momento se tratan como si todavía no se
  # hubieran cargado. nil (admin, PDF) = todo lo cargado.
  def initialize(investor:, report_month:, operating_cutoff: nil)
    @investor = investor
    @report_month = report_month.to_date.beginning_of_month
    @operating_cutoff = operating_cutoff
  end

  def build
    annex_rows = build_annex_rows
    dashboard = InvestorPortfolioDashboardPayload.gross(investor: @investor) || {}
    summary = build_summary(dashboard, annex_rows:)
    align_entry_month_return!(annex_rows, summary)
    month_key = @report_month.strftime('%Y-%m')

    {
      investor: {
        id: @investor.id,
        name: @investor.name,
        email: @investor.email,
      },
      report_month: @report_month.strftime('%Y-%m'),
      summary: summary,
      annex_rows: annex_rows,
      # The report month's own row: "Rendimiento mensual" in the PDF, the
      # admin's Inversores tab and the investor app all read it from here.
      month_row: annex_rows.find { |r| r[:month] == month_key && !r[:opening_snapshot] && !r[:entry_row] },
    }
  end

  private

  # If the investor's entire history is this one report month, "rendimiento
  # mensual" and "acumulado desde el ingreso" cover the exact same period -
  # but they're computed via different formulas (this row: net return
  # over that month's deposit; since_entry: the TWR-unwound summary figure
  # - see accumulated_net_as_of), so without this they can show two
  # different-looking numbers for what's actually the same thing (seen in
  # production: Matías Di Giano showed +1,4% rendimiento mensual vs +1,3%
  # acumulado, despite September being his only month ever). Overriding the
  # row with the summary figure keeps both readings identical whenever
  # they're describing the same period.
  def align_entry_month_return!(annex_rows, summary)
    key = @report_month.strftime('%Y-%m')
    return unless summary[:year_opening_date].to_s.start_with?(key)

    # Only platform-computed rows are subject to the previous_close=0 bug
    # this works around (see build_platform_row) - a spreadsheet-imported
    # row's return_percent/return_usd already came straight from the import
    # and was never computed that way, so it stays as-is. Overriding it here
    # would instead replace a trusted imported figure with
    # accumulated_since_entry, which depends on dashboard fields
    # (strategy_return_all_*) that aren't guaranteed to be populated/current
    # for every spreadsheet-only investor.
    row = annex_rows.find { |r| r[:month] == key && !r[:opening_snapshot] && !r[:entry_row] && r[:source] == 'platform' }
    return unless row

    row[:return_percent] = summary[:accumulated_since_entry_percent]
    row[:return_usd] = summary[:accumulated_since_entry_usd]
  end

  def build_summary(dashboard, annex_rows:)
    year_opening = year_opening_snapshot(annex_rows)
    as_of = effective_month_end(@report_month)
    portfolio = @investor.portfolio

    since_entry = accumulated_net_as_of(
      gross_usd: dashboard[:strategyReturnAllUSD], gross_percent: dashboard[:strategyReturnAllPercent], as_of:,
      from: nil, stored_baseline: portfolio&.strategy_return_all_usd.present?
    )
    since_year_start = accumulated_net_as_of(
      gross_usd: dashboard[:strategyReturnYtdUSD], gross_percent: dashboard[:strategyReturnYtdPercent], as_of:,
      from: Time.zone.local(@report_month.year, 1, 1), stored_baseline: portfolio&.strategy_return_ytd_usd.present?
    )

    {
      portfolio_value_usd: portfolio_value_for_summary,
      winbit_monthly_return_percent: winbit_monthly_percent(@report_month),
      # Ingresos netos (depositos - retiros), igual que Portfolio#total_invested.
      net_contributed_usd: dashboard[:totalInvested],
      # Depositos - retiros de por vida (a diferencia de net_contributed_usd,
      # este sí descuenta lo retirado - ingresos menos retiros, nada más;
      # las comisiones son un costo, no una reducción del capital aportado.
      # total_invested nunca baja con retiros en el resto de la app, pero
      # para este reporte también hace falta el neto real).
      net_contributed_after_withdrawals_usd: lifetime_net_contributed,
      # "Rebobinado" a report_month + neto de comisión (ver accumulated_net_as_of):
      # sigue partiendo de strategy_return_all_*/strategy_return_ytd_* (necesario
      # para inversores "genesis", cuya ganancia real previa a la migración de
      # planilla no está en PortfolioHistory como filas separadas para sumar),
      # pero ya no arrastra días posteriores al mes del reporte ni comisión sin
      # descontar.
      accumulated_since_entry_usd: since_entry[:usd],
      accumulated_since_entry_percent: since_entry[:percent],
      accumulated_2026_usd: since_year_start[:usd],
      accumulated_2026_percent: since_year_start[:percent],
      # Snapshot used as the YTD chart/table's starting point (see DocumentData).
      year_opening_date: year_opening[:date],
      year_opening_balance_usd: year_opening[:balance],
    }
  end

  # strategy_return_all_*/strategy_return_ytd_* (dashboard[:strategyReturnAllUSD] etc.) compound
  # daily via DailyOperatingResultApplicator#compound_strategy_returns! with no awareness of
  # report_month - they're always "as of right now". When a report is generated later than its
  # own month (which the new PDF/Excel download flow makes routine - any past month, any day),
  # they silently include every day since. They're also always gross: TRADING_FEE never touches
  # them.
  #
  # This rewinds the live figure to `as_of` instead of re-deriving it from scratch (re-deriving
  # from annex_rows alone would lose "genesis" investors' real pre-migration history, which only
  # exists baked into this compounding baseline, not as separate PortfolioHistory rows) and then
  # nets out trading fees paid in that same window (StrategyReturnNetOfFees - the same
  # netting InvestorPortfolioDashboardPayload applies to the admin and investor-app figures).
  #
  # USD accumulates additively (one delta per day - see compound_strategy_returns!), so
  # unwinding it is a plain subtraction of what happened after the cutoff. Percent compounds
  # multiplicatively, so unwinding divides out the product of each subsequent day's factor
  # (DailyOperatingResult#percent, firm-wide, same for every investor).
  #
  # Todo lo anterior vale solo cuando `portfolio.strategy_return_all_usd`/`strategy_return_ytd_usd`
  # está poblado (`stored_baseline:`) - es decir, hay una base de compounding real para rebobinar.
  # Cuando es nil (cualquier inversor nativo de la plataforma, sin migración de planilla, mientras
  # DailyOperatingResultApplicator nunca haya tenido un valor previo para seguir acumulando),
  # InvestorPortfolioDashboardPayload cae a TimeWeightedReturnCalculator, que ya neta TRADING_FEE
  # dentro de su pnl_usd/twr_percent (comentario propio de esa clase: "Trading fees reduce return
  # automatically because they reduce balances"). Restarle fees_as_of a eso cobra la comisión dos
  # veces - confirmado en producción para varios inversores sin historial migrado que ya tuvieron
  # al menos un cobro de comisión (Cecilia Sarli, Matías Di Giano, Jaime García Méndez, Marcela
  # Manavella): en todos los casos el reporte mostraba el neto real menos la comisión otra vez.
  # Para ese caso no hay una cifra en vivo que rebobinar, así que se le pide directamente a la
  # calculadora la ventana que termina en `as_of`.
  def accumulated_net_as_of(gross_usd:, gross_percent:, as_of:, from:, stored_baseline:)
    return { usd: 0.0, percent: 0.0 } if gross_usd.nil? || gross_percent.nil?

    unless stored_baseline
      twr = TimeWeightedReturnCalculator.for_investor(
        investor_id: @investor.id, from: from, to: as_of, hide_operating_after: @operating_cutoff
      )
      return { usd: twr.pnl_usd.round(2), percent: twr.twr_percent.round(4) }
    end

    # Las operativas sin publicar al inversor se desandan igual que las
    # posteriores al mes del reporte; las comisiones se netean hasta as_of.
    operating_as_of = @operating_cutoff ? [ as_of, @operating_cutoff ].min : as_of

    usd_after_cutoff = bd(
      @investor.portfolio_histories
               .where(event: 'OPERATING_RESULT', status: 'COMPLETED')
               .where('date > ?', operating_as_of)
               .sum(:amount).to_s
    )

    daily_factor_after_cutoff = DailyOperatingResult
                                .where('date > ?', operating_as_of.to_date)
                                .pluck(:percent)
                                .reduce(bd('1')) { |acc, pct| acc * (bd('1') + (bd(pct.to_s) / 100)) }

    current_factor = bd('1') + (bd(gross_percent.to_s) / 100)
    factor_as_of = daily_factor_after_cutoff.positive? ? current_factor / daily_factor_after_cutoff : current_factor

    gross_usd_as_of = bd(gross_usd.to_s) - usd_after_cutoff
    gross_percent_as_of = (factor_as_of - bd('1')) * 100

    StrategyReturnNetOfFees.call(
      investor_id: @investor.id, gross_usd: gross_usd_as_of, gross_percent: gross_percent_as_of,
      from: from, to: as_of
    )
  end

  # For an investor already active before the report year, this is simply
  # their balance at Jan 1st (the last annex row before the year). For an
  # investor whose first ever ingreso happened *during* the report year, Jan
  # 1st would show a misleading $0 - instead this returns the date/balance of
  # their real primer ingreso that year, so "Saldo inicial <year>" reflects
  # when their money actually started working, not the calendar year start.
  def year_opening_snapshot(annex_rows)
    year_start = Date.new(@report_month.year, 1, 1)
    year_key = year_start.strftime('%Y-%m')

    pre_year_row = annex_rows.reverse_each.find { |r| r[:month] < year_key }
    return { date: year_start.strftime('%Y-%m-%d'), balance: pre_year_row[:portfolio_value] } if pre_year_row

    # No history before the year: this investor's genesis falls inside it.
    # A real spreadsheet-imported entry row already carries their true
    # ingreso month/balance - trust it directly. The synthetic platform
    # placeholder (source: 'platform') is not a real event, so it's ignored
    # in favor of the first month where a real deposit actually landed.
    real_entry = annex_rows.find { |r| r[:entry_row] && r[:source] == 'spreadsheet' }
    return { date: "#{real_entry[:month]}-01", balance: real_entry[:portfolio_value] } if real_entry

    first_active_row = annex_rows.find do |r|
      !r[:entry_row] && !r[:opening_snapshot] && r[:portfolio_value].to_f != 0
    end
    return { date: year_start.strftime('%Y-%m-%d'), balance: 0.0 } unless first_active_row

    { date: first_deposit_date_in(first_active_row[:month]), balance: first_active_row[:portfolio_value] }
  end

  def first_deposit_date_in(month_key)
    month = Date.strptime("#{month_key}-01", '%Y-%m-%d')
    date = PortfolioHistory
           .where(investor_id: @investor.id, status: 'COMPLETED', event: %w[DEPOSIT REFERRAL_COMMISSION])
           .where(date: month.beginning_of_month.beginning_of_day..month.end_of_month.end_of_day)
           .order(:date, :created_at)
           .pick(:date)
    (date || month).to_date.strftime('%Y-%m-%d')
  end

  def lifetime_net_contributed
    flows = aggregate_flows(Time.zone.local(2000, 1, 1), effective_month_end(@report_month))
    (bd(flows[:deposits]) - bd(flows[:withdrawals])).round(2, :half_up).to_f
  end

  def portfolio_value_for_summary
    portfolio = @investor.portfolio
    return portfolio_value_at_month_end(@report_month) unless portfolio

    if @report_month == Date.current.beginning_of_month
      (bd(portfolio.current_balance) - hidden_operating_usd).round(2, :half_up).to_f
    else
      portfolio_value_at_month_end(@report_month)
    end
  end

  def build_annex_rows
    rows = spreadsheet_rows
    migrated_from_spreadsheet = rows.present?
    # Investors with no spreadsheet history (joined after the migration cutoff,
    # entirely native to the platform) have no opening_snapshot/entry_row -
    # synthesize their entry at 0, same as an imported investor's genesis row
    # would be, so the Anexo table has a starting point to show/label.
    rows << synthetic_entry_row if rows.empty?

    platform_start = SPREADSHEET_LAST_MONTH.next_month
    month = platform_start
    # Months before the investor's real first deposit are always $0 (see
    # portfolio_value_at) - not appending them keeps the Anexo table/chart
    # starting from when their money actually arrived, instead of a run of
    # empty rows back to the platform's own start date (May 2026) for
    # anyone who joined later. previous_row stays the synthetic/spreadsheet
    # entry across every skipped month, which is the same $0 baseline those
    # rows would have chained through anyway, so this doesn't change the
    # math for the first real row.
    entered = migrated_from_spreadsheet

    while month <= @report_month
      row = build_platform_row(month, previous_row: rows.last, migrated_from_spreadsheet:)
      entered ||= row[:portfolio_value].to_f != 0 || row[:deposits].to_f != 0
      rows << row if entered
      month = month.next_month
    end

    rows
  end

  def synthetic_entry_row
    serialize_row(
      month: SPREADSHEET_LAST_MONTH.strftime('%Y-%m'),
      return_percent: nil,
      return_usd: nil,
      deposits: 0,
      withdrawals: 0,
      service_cost: 0,
      portfolio_value: 0,
      opening_snapshot: false,
      entry_row: true,
      source: 'platform',
    )
  end

  # Each month's result comes from the table's own values, the same as for
  # platform rows: value - previous value - deposits + withdrawals, over the
  # previous value (or the deposits, for a first month). The spreadsheet's own
  # RDO M $ / % are not used: they were gross of the service cost and its
  # percent was the firm-wide one, which doesn't hold for an investor who
  # deposited or withdrew that month.
  def spreadsheet_rows
    previous_value = nil
    @investor.investor_monthly_annex_rows.spreadsheet.ordered.map do |row|
      result = spreadsheet_result(row, previous_value)
      previous_value = row.portfolio_value
      serialize_row(
        month: row.month,
        return_percent: result[:percent],
        return_usd: result[:usd],
        deposits: row.deposits.to_f,
        withdrawals: row.withdrawals.to_f,
        service_cost: row.service_cost.to_f,
        portfolio_value: row.portfolio_value&.to_f,
        opening_snapshot: row.opening_snapshot,
        entry_row: row.entry_row,
        source: row.source,
      )
    end
  end

  def spreadsheet_result(row, previous_value)
    if previous_value.nil? || row.portfolio_value.nil?
      return { usd: row.return_usd&.to_f, percent: row.return_percent&.to_f }
    end

    usd = (bd(row.portfolio_value) - bd(previous_value) - bd(row.deposits.to_f) + bd(row.withdrawals.to_f)).round(2, :half_up)
    base = previous_value.to_f.positive? ? bd(previous_value) : bd(row.deposits.to_f)
    percent = base.positive? ? ((usd / base) * 100).round(2, :half_up).to_f : 0.0
    { usd: usd.to_f, percent: percent }
  end

  def build_platform_row(month, previous_row:, migrated_from_spreadsheet:)
    month_start = month.beginning_of_month
    month_end = effective_month_end(month)
    flow_start = flow_start_for(month, month_start, migrated_from_spreadsheet:)

    flows = aggregate_flows(flow_start, month_end)
    end_value = portfolio_value_at(month_end)
    previous_close = previous_row&.dig(:portfolio_value).to_f

    # Net of the service cost: the cost is a balance drop like any other, so
    # it's already out of end_value. The CST column still shows it on its own.
    net_return_usd = (
      bd(end_value) - bd(previous_close) - bd(flows[:deposits]) + bd(flows[:withdrawals])
    ).round(2, :half_up)

    # For an investor's first-ever month, previous_close is 0 - there's no
    # prior balance to measure a percent return against. The capital they
    # actually had at risk that month is what they deposited, not $0, so
    # fall back to that instead of forcing a flat 0% (which hid real gains/
    # losses for anyone who joined mid-year and only caught part of the
    # month's trading days - e.g. an investor who deposits right before the
    # month's last trade shouldn't show 0,0% just because they had no
    # balance before that deposit).
    base_capital = previous_close.positive? ? bd(previous_close) : bd(flows[:deposits])
    return_percent = if base_capital.positive?
                       ((net_return_usd / base_capital) * 100).round(2, :half_up)
    else
                       BigDecimal('0')
    end

    serialize_row(
      month: month,
      return_percent: return_percent.to_f,
      return_usd: net_return_usd.to_f,
      deposits: flows[:deposits],
      withdrawals: flows[:withdrawals],
      service_cost: flows[:service_cost],
      portfolio_value: end_value,
      opening_snapshot: false,
      entry_row: false,
      source: 'platform',
    )
  end

  def aggregate_flows(from_time, to_time)
    histories = PortfolioHistory
                .where(investor_id: @investor.id, status: 'COMPLETED')
                .where(date: from_time..to_time)

    deposits = bd('0')
    withdrawals = bd('0')
    service_cost = bd('0')

    histories.find_each do |h|
      amount = bd(h.amount.to_s).abs
      case h.event
      when 'DEPOSIT', 'REFERRAL_COMMISSION'
        deposits += amount
      when 'DEPOSIT_REVERSAL'
        deposits -= amount
      when 'WITHDRAWAL'
        withdrawals += amount
      when 'WITHDRAWAL_REVERSAL'
        withdrawals -= amount
      when 'TRADING_FEE'
        service_cost += amount
      end
    end

    {
      deposits: deposits.round(2).to_f,
      withdrawals: withdrawals.round(2).to_f,
      service_cost: service_cost.round(2).to_f,
    }
  end

  # The May 2026 genesis migration dumped a lump-sum "catch-up" deposit/result
  # for every *migrated* investor dated May 1-3; excluding that window keeps
  # it from being double-counted as real May activity. Investors with no
  # spreadsheet history never had a genesis lump to exclude - for them this
  # window is just their first few real days on the platform, so the normal
  # month start applies.
  def flow_start_for(month, month_start, migrated_from_spreadsheet:)
    return POST_GENESIS_FLOW_START if migrated_from_spreadsheet && month == Date.new(2026, 5, 1)

    month_start.beginning_of_day
  end

  # Current month: include all of today (through end_of_day), not Time.current.
  # Daily operativa is stamped at 17:00 (movement_time); generating the report
  # earlier in the day would otherwise exclude today's OPERATING_RESULT.
  def effective_month_end(month)
    if month == Date.current.beginning_of_month
      Date.current.end_of_day
    else
      month.end_of_month.end_of_day
    end
  end

  def portfolio_value_at(time)
    last = PortfolioHistory
           .where(investor_id: @investor.id, status: 'COMPLETED')
           .where('date <= ?', time)
           .order(date: :desc, created_at: :desc)
           .limit(1)
           .pick(:new_balance)

    return (bd(last) - hidden_operating_usd(up_to: time)).round(2, :half_up).to_f if last

    annex_value = @investor.investor_monthly_annex_rows.spreadsheet
                           .where(month: ..time.to_date.beginning_of_month)
                           .order(month: :desc)
                           .limit(1)
                           .pick(:portfolio_value)
    return annex_value.to_f if annex_value

    # No PortfolioHistory and no spreadsheet row at/before `time` means this
    # investor genuinely had nothing with the fund yet at that point - 0, not
    # Portfolio#current_balance (today's live balance). Falling back to
    # current_balance here back-dates "today's balance" onto every month
    # before a late-joining investor's real first deposit (each one gets
    # built via build_platform_row from May 2026 onward regardless of when
    # they actually joined): those phantom months then show flat 0% (no
    # previous value to compare against), and the month they actually DO
    # deposit swings to a nonsense deeply negative return, since that
    # month's math subtracts the phantom "previous" balance and the real
    # deposit from the real end value (e.g. an investor whose only ever
    # activity is a $2000 deposit this month showed -99%, -$2000 for it,
    # instead of their real ~0% / small trading result).
    0.0
  end

  def portfolio_value_at_month_end(month)
    portfolio_value_at(effective_month_end(month))
  end

  def winbit_monthly_percent(month)
    start_date = month.beginning_of_month
    end_date = month.end_of_month

    results = DailyOperatingResult.where(date: start_date..end_date)
    results = results.where(date: ..@operating_cutoff.to_date) if @operating_cutoff
    return 0.0 if results.empty?

    factor = results.reduce(BigDecimal('1')) do |acc, r|
      acc * (BigDecimal('1') + (BigDecimal(r.percent.to_s) / 100))
    end

    ((factor - 1) * 100).round(2, :half_up).to_f
  end

  def serialize_row(month:, return_percent:, return_usd:, deposits:, withdrawals:, service_cost:,
                    portfolio_value:, opening_snapshot:, entry_row:, source:)
    month_key = month.is_a?(Date) ? month.strftime('%Y-%m') : month.to_s
    {
      month: month_key,
      label: row_label(month_key, opening_snapshot:, entry_row:),
      return_percent: opening_snapshot || entry_row ? nil : return_percent,
      return_usd: opening_snapshot || entry_row ? nil : return_usd,
      deposits: deposits,
      withdrawals: withdrawals,
      service_cost: service_cost,
      portfolio_value: portfolio_value,
      opening_snapshot: opening_snapshot,
      entry_row: entry_row,
      source: source,
    }
  end

  def row_label(month_key, opening_snapshot:, entry_row:)
    return 'INGRESO' if entry_row

    self.class.month_label(month_key)
  end

  # "2026-02" -> "Feb-26", always in Spanish (not the system locale).
  def self.month_label(month_key)
    year, month = month_key.to_s.split('-').map(&:to_i)
    return month_key.to_s unless year && month&.between?(1, 12)

    "#{MONTH_ABBREVIATIONS[month - 1]}-#{format('%02d', year % 100)}"
  end

  def hidden_operating_usd(up_to: nil)
    InvestorPublication.hidden_operating_usd(investor_id: @investor.id, cutoff: @operating_cutoff, up_to: up_to)
  end

  def bd(value)
    BigDecimal(value.to_s)
  end
end
