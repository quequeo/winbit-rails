class PublicPortfolioHistoryItemSerializer
  # balance_offset: USD de operativas todavía no publicadas al inversor que ya
  # están dentro de los saldos guardados de este movimiento (se descuentan).
  def initialize(history, extra: {}, balance_offset: 0)
    @history = history
    @extra = extra
    @balance_offset = BigDecimal(balance_offset.to_s)
  end

  def as_json(*)
    {
      id: history.id,
      investorId: history.investor_id,
      date: history.date,
      event: history.event,
      operationNumber: history.operation_number,
      amount: history.amount.to_f,
      previousBalance: published_balance(history.previous_balance),
      newBalance: published_balance(history.new_balance),
      status: history.status,
      createdAt: history.created_at
    }.merge(extra)
  end

  private

  attr_reader :history, :extra, :balance_offset

  def published_balance(value)
    return value.to_f if balance_offset.zero?

    (BigDecimal(value.to_s) - balance_offset).round(2, :half_up).to_f
  end
end
