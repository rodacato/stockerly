require "rails_helper"

# The script itself, over a stand-in for yfinance: only it can tell a stock that never split
# from one Yahoo did not answer about.
RSpec.describe "lib/python/yahoo.py splits", :real_subprocess do
  let(:yfinance) do
    <<~PYTHON
      import datetime

      class Series:
          def __init__(self, pairs): self.pairs = pairs
          def __ne__(self, other): return [value != other for _, value in self.pairs]
          def __getitem__(self, mask): return Series([pair for pair, keep in zip(self.pairs, mask) if keep])
          def items(self): return self.pairs

      class Frame:
          def __init__(self, values): self.values, self.empty = values, not values
          def __getitem__(self, column):
              assert column == "Stock Splits"
              return Series([(datetime.datetime(2026, 1, day + 1), value) for day, value in enumerate(self.values)])

      class Ticker:
          def __init__(self, symbol): self.symbol = symbol
          def history(self, period, auto_adjust): return Frame({"SPLIT.MX": [0.0, 10.0], "NEVER.MX": [0.0, 0.0]}.get(self.symbol, []))
    PYTHON
  end

  around do |example|
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "yfinance.py"), yfinance)
      before = ENV["PYTHONPATH"]
      ENV["PYTHONPATH"] = dir
      example.run
    ensure
      ENV["PYTHONPATH"] = before
    end
  end

  def splits(symbol) = PythonRunner.call("yahoo.py", "splits", symbol)

  it "lists them, answers none for what never split, and fails when nothing came back" do
    expect(splits("SPLIT.MX").value!).to eq([ { "date" => "2026-01-02", "ratio" => 10.0 } ])
    expect(splits("NEVER.MX").value!).to eq([])
    expect(splits("GONE.MX").failure.first).to eq(:not_found)
  end
end
