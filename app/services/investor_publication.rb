# frozen_string_literal: true

require 'bigdecimal'

# Lo que ve el inversor (winbit-app y API pública) se actualiza una vez por
# día, a las 19:00 de Argentina, con todo junto: operativa, ingresos, retiros y
# comisiones. Antes de esa hora ve capital, rendimientos e historial tal como
# estaban ayer a las 19:00, aunque en el admin ya esté todo cargado. El estado
# de las solicitudes (aprobada) y el aviso push siguen llegando en el momento.
#
# El admin y el PDF mensual no pasan por acá: ven todo apenas se carga.
module InvestorPublication
  ZONE = ActiveSupport::TimeZone['America/Argentina/Buenos_Aires']
  PUBLISH_HOUR = 19

  module_function

  # Último día cuya actualización de las 19:00 ya ve el inversor.
  def published_through(now = Time.current)
    local = now.in_time_zone(ZONE)
    local.hour >= PUBLISH_HOUR ? local.to_date : local.to_date - 1
  end

  # Momento de la última publicación: los movimientos (PortfolioHistory)
  # fechados después todavía no se le muestran al inversor.
  def cutoff(now = Time.current)
    publication_on(published_through(now))
  end

  def next_publication_at(now = Time.current)
    publication_on(published_through(now) + 1)
  end

  def publication_on(day)
    ZONE.local(day.year, day.month, day.day, PUBLISH_HOUR).in_time_zone
  end

  def hidden_histories(investor_id:, cutoff:)
    PortfolioHistory.where(investor_id: investor_id, status: 'COMPLETED').where('date > ?', cutoff)
  end

  # Cuánto cambió el capital después del corte (lo que todavía no se ve).
  def hidden_balance_delta(investor_id:, cutoff:)
    return BigDecimal('0') if cutoff.nil?

    balance_deltas(hidden_histories(investor_id: investor_id, cutoff: cutoff)).sum(BigDecimal('0'))
  end

  # Retiros, comisiones y reversos sin publicar: todo lo que bajó el capital
  # después del corte, salvo la operativa.
  def hidden_outflows(investor_id:, cutoff:)
    return BigDecimal('0') if cutoff.nil?

    scope = hidden_histories(investor_id: investor_id, cutoff: cutoff).where.not(event: 'OPERATING_RESULT')
    balance_deltas(scope).sum(BigDecimal('0')) { |delta| delta.negative? ? -delta : BigDecimal('0') }
  end

  # Ingresos sin publicar, con la misma regla que PortfolioRecalculator:
  # depósitos + comisiones por referido − reversos de depósito.
  def hidden_total_invested_delta(investor_id:, cutoff:)
    return BigDecimal('0') if cutoff.nil?

    sums = hidden_histories(investor_id: investor_id, cutoff: cutoff)
           .where(event: %w[DEPOSIT REFERRAL_COMMISSION DEPOSIT_REVERSAL])
           .group(:event).sum(:amount)
    BigDecimal(sums.fetch('DEPOSIT', 0).to_s) + BigDecimal(sums.fetch('REFERRAL_COMMISSION', 0).to_s) -
      BigDecimal(sums.fetch('DEPOSIT_REVERSAL', 0).to_s)
  end

  def hidden_operating_usd(investor_id:, cutoff:)
    return BigDecimal('0') if cutoff.nil?

    scope = hidden_histories(investor_id: investor_id, cutoff: cutoff).where(event: 'OPERATING_RESULT')
    BigDecimal(scope.sum(:amount).to_s)
  end

  # Producto de (1 + %) de las operativas sin publicar que se le aplicaron al
  # inversor, para desandar los rendimientos compuestos guardados en Portfolio.
  def hidden_operating_factor(investor_id:, cutoff:)
    return BigDecimal('1') if cutoff.nil?

    dates = hidden_histories(investor_id: investor_id, cutoff: cutoff)
            .where(event: 'OPERATING_RESULT').pluck(:date).map(&:to_date).uniq
    return BigDecimal('1') if dates.empty?

    DailyOperatingResult.where(date: dates).pluck(:percent).reduce(BigDecimal('1')) do |acc, pct|
      acc * (BigDecimal('1') + (BigDecimal(pct.to_s) / 100))
    end
  end

  # Capital que ve el inversor: el de la última publicación.
  def published_balance(portfolio:, cutoff:)
    BigDecimal(portfolio.current_balance.to_s) - hidden_balance_delta(investor_id: portfolio.investor_id, cutoff: cutoff)
  end

  # Lo que el inversor puede pedir retirar: el menor entre el capital publicado
  # (menos los retiros y comisiones ya aprobados que todavía no se reflejan) y
  # el capital real, menos los retiros pendientes. Así nunca ve ni puede pedir
  # más de lo que hay: si el día fue negativo, manda el capital real.
  def withdrawable_usd(investor:, now: Time.current, excluding_request_id: nil)
    portfolio = investor.portfolio
    return BigDecimal('0') unless portfolio

    at = cutoff(now)
    published = published_balance(portfolio: portfolio, cutoff: at) - hidden_outflows(investor_id: investor.id, cutoff: at)
    real = BigDecimal(portfolio.current_balance.to_s)

    pending = investor.investor_requests.where(request_type: 'WITHDRAWAL', status: 'PENDING')
    pending = pending.where.not(id: excluding_request_id) if excluding_request_id
    available = [ published, real ].min - BigDecimal(pending.sum(:amount).to_s)

    [ available, BigDecimal('0') ].max.round(2, :down)
  end

  def balance_deltas(scope)
    scope.pluck(:previous_balance, :new_balance).map do |prev, new_balance|
      BigDecimal(new_balance.to_s) - BigDecimal(prev.to_s)
    end
  end
end
