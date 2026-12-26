require "rails_helper"

RSpec.describe "Trade management", type: :system do
  before do
    driven_by :rack_test
  end

  let!(:user) { create(:user, email: "trade_mgmt@test.com", password: "password123", onboarded_at: Time.current) }
  let!(:portfolio) { create(:portfolio, user: user) }
  let!(:asset) { create(:asset, :stock, symbol: "AAPL", name: "Apple Inc.", current_price: 189.0) }
  let!(:position) { create(:position, portfolio: portfolio, asset: asset, shares: 10.0, avg_cost: 150.0, status: :open) }
  let!(:trade) do
    create(:trade, portfolio: portfolio, asset: asset, position: position,
           side: :buy, shares: 10.0, price_per_share: 150.0, total_amount: 1500.0,
           executed_at: 2.days.ago)
  end

  before do
    visit login_path
    fill_in "Correo electrónico", with: "trade_mgmt@test.com"
    fill_in "Contraseña", with: "password123"
    click_button "Iniciar sesión"
  end

  it "shows the trade log with its per-row actions" do
    visit positions_path

    expect(page).to have_content("Movimientos")
    expect(page).to have_content("AAPL")
    # The cards carry icon buttons with aria-labels, not a column header
    # (KIT-4), so the href is what identifies them.
    expect(page).to have_link(href: edit_trade_path(trade))
    expect(page).to have_link(href: confirm_destroy_trade_path(trade))
  end

  it "excludes soft-deleted trades from the list" do
    trade.discard!
    visit positions_path

    expect(page).not_to have_content("AAPL")
    expect(page).to have_content("Aún no registras movimientos")
  end

  it "shows edit and delete buttons for recent trades" do
    visit positions_path

    expect(page).to have_css("[data-icon='edit']")
    expect(page).to have_css("[data-icon='delete']")
  end

  it "hides action buttons for old trades" do
    trade.update_columns(executed_at: 31.days.ago, created_at: 31.days.ago)
    visit positions_path

    expect(page).not_to have_css("[data-icon='edit']")
    expect(page).not_to have_css("[data-icon='delete']")
  end
end
