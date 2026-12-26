require "rails_helper"

RSpec.describe MarketData::Domain::RiskSection do
  it "takes the section itself, not the index nor a cross reference" do
    html = <<~HTML
      <html><head><style>p { color: red }</style></head><body>
      <table><tr><td>Item 1A.</td><td>Risk Factors</td><td>12</td></tr><tr><td>Item 1B.</td><td>Unresolved Staff Comments</td></tr></table>
      <p>Item 1. Business</p><p>We make things. See Item 1A for risks.</p>
      <div><span>Item&nbsp;1A.</span> <b>Risk Factors</b></div>
      <p>We depend on a single supplier for our most important part.</p><p>Losing it would delay our products.</p>
      <p>Item 1B. Unresolved Staff Comments</p><p>None.</p></body></html>
    HTML

    expect(described_class.call(html)).to eq("Item 1A. Risk Factors\nWe depend on a single supplier for our most important part.\nLosing it would delay our products.")
  end

  it "goes on through the title printed again on every page" do
    html = "<p>Item 1A. Risk Factors</p><p>One supplier.</p><p>Item 1A. Risk Factors (continued)</p><p>One customer.</p><p>Item 5. Other</p><p>No.</p>"
    expect(described_class.call(html)).to eq("Item 1A. Risk Factors\nOne supplier.\nItem 1A. Risk Factors (continued)\nOne customer.")
  end

  it "does not take a line of the source for a title" do
    html = "<p>Item 1A. Risk Factors</p><p>We depend on others, as described in\nItem 7. Management's Discussion.</p><p>One customer.</p><p>Item 2. Other</p>"
    expect(described_class.call(html)).to end_with("One customer.")
  end

  it "is empty when the report has none, rather than the whole report" do
    expect(described_class.call("<p>Item 1. Business</p><p>We make things.</p>")).to eq("")
  end
end
