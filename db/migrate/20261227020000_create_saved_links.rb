class CreateSavedLinks < ActiveRecord::Migration[8.1]
  def change
    create_table :saved_links do |t|
      t.references :portfolio, null: false, foreign_key: true
      t.references :asset, null: false, foreign_key: true
      t.string :url, null: false
      t.string :title
      t.text :quote
      t.timestamps
    end
  end
end
