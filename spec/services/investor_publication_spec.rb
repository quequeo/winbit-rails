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

  describe '.cutoff and .next_publication_at' do
    it 'is the last 19:00 (Argentina) and the next one' do
      expect(described_class.cutoff(art('2026-12-10 18:30'))).to eq(art('2026-12-09 19:00'))
      expect(described_class.next_publication_at(art('2026-12-10 18:30'))).to eq(art('2026-12-10 19:00'))
      expect(described_class.cutoff(art('2026-12-10 19:05'))).to eq(art('2026-12-10 19:00'))
      expect(described_class.next_publication_at(art('2026-12-10 19:05'))).to eq(art('2026-12-11 19:00'))
    end

    it 'leaves the operating result of the day (stamped at 17:00 in Time.zone) out until 19:00' do
      result_time = Time.zone.local(2026, 12, 10, 17, 0, 0)

      expect(result_time).to be > described_class.cutoff(art('2026-12-10 18:30'))
      expect(result_time).to be <= described_class.cutoff(art('2026-12-10 19:05'))
    end

    it 'leaves a movement approved after 19:00 for the next day' do
      approved_at = art('2026-12-10 20:15')

      expect(approved_at).to be > described_class.cutoff(art('2026-12-10 21:00'))
      expect(approved_at).to be <= described_class.cutoff(art('2026-12-11 19:00'))
    end
  end
end
