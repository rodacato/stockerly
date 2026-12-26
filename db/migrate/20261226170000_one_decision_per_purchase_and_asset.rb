class OneDecisionPerPurchaseAndAsset < ActiveRecord::Migration[8.1]
  def change
    add_index :decisions, %i[purchase_key asset_id], unique: true, where: "purchase_key IS NOT NULL"
  end
end
