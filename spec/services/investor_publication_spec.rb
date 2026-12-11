# frozen_string_literal: true

require 'rails_helper'

RSpec.describe InvestorPublication do
  def art(str)
    described_class::ZONE.parse(str)
  end

  describe '.published_through' do
    it 'is yesterday before 19:00 (Argentina)' do
      expect(described_class.published_through(art('2026-12-10 18:59'))).to eq(Date.new(2026, 12, 9))
    end

    it 'is today from 19:00 (Argentina)' do
      expect(described_class.published_through(art('2026-12-10 19:00'))).to eq(Date.new(2026, 12, 10))
    end

    it 'uses the Argentine date even when it is already tomorrow in UTC' do
      expect(described_class.published_through(art('2026-12-10 22:30'))).to eq(Date.new(2026, 12, 10))
    end

    it 'is yesterday early in the morning' do
      expect(described_class.published_through(art('2026-12-11 00:30'))).to eq(Date.new(2026, 12, 10))
    end
  end

  describe '.operating_cutoff' do
    it 'leaves out the operating result of the day (stamped at 17:00) until 19:00' do
      result_time = Time.zone.local(2026, 12, 10, 17, 0, 0)

      expect(result_time).to be > described_class.operating_cutoff(art('2026-12-10 18:30'))
      expect(result_time).to be <= described_class.operating_cutoff(art('2026-12-10 19:05'))
    end
  end
end
