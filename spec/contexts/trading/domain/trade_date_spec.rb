require "rails_helper"

RSpec.describe Trading::Domain::TradeDate do
  include ActiveSupport::Testing::TimeHelpers

  describe ".fault" do
    it "passes a past date" do
      expect(described_class.fault(90.days.ago.to_date.to_s)).to be_nil
    end

    it "passes today" do
      expect(described_class.fault(LocalDay.today.to_s)).to be_nil
    end

    it "reads a timestamp, not only a date" do
      expect(described_class.fault(2.hours.ago.iso8601)).to be_nil
    end

    it "reports a date the clock cannot read" do
      expect(described_class.fault("no-es-fecha")).to eq(:invalid)
    end

    it "reports a blank string rather than passing it" do
      expect(described_class.fault("")).to eq(:invalid)
    end

    it "reports a date that has not happened" do
      expect(described_class.fault((LocalDay.today + 1).to_s)).to eq(:future)
    end

    it "goes by the day in Mexico, where the evening is still today" do
      travel_to(Time.utc(2026, 12, 27, 1)) do
        expect(described_class.fault("2026-12-27")).to eq(:future)
        expect(described_class.fault("2026-12-26")).to be_nil
        expect(described_class.fault("2026-12-27T00:00")).to be_nil
        expect(described_class.fault("2026-12-27T00:00:00Z")).to be_nil
        expect(described_class.fault("2026-12-27T05:00")).to eq(:future)
      end
    end
  end
end
