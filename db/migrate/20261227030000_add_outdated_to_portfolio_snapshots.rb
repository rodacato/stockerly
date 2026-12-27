class AddOutdatedToPortfolioSnapshots < ActiveRecord::Migration[8.1]
  def change
    add_column :portfolio_snapshots, :outdated, :boolean, null: false, default: false
  end
end
