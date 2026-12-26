class ThinkAPurchase < ActiveRecord::Migration[8.1]
  def change
    add_column :portfolios, :before_buying, :jsonb, null: false, default: {}
    add_column :decisions, :purchase_key, :uuid
  end
end
