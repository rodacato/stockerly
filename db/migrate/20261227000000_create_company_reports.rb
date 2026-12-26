class CreateCompanyReports < ActiveRecord::Migration[8.1]
  def change
    create_table :company_reports do |t|
      t.references :asset, null: false, foreign_key: true
      t.string :form, :accession, :url, null: false
      t.date :filed_on, null: false
      t.text :risk_text, null: false, default: ""
      t.timestamps
      t.index [ :asset_id, :accession ], unique: true
    end

    create_table :report_checks do |t|
      t.references :asset, null: false, foreign_key: true, index: { unique: true }
      t.boolean :listed, null: false, default: true
      t.datetime :checked_at
      t.string :read_accession
      t.integer :attempts, null: false, default: 0
      t.timestamps
    end

    create_table :asset_risks do |t|
      t.references :company_report, null: false, foreign_key: true
      t.string :title, :summary, null: false
      t.text :quote, null: false
      t.boolean :fresh, null: false, default: false
      t.timestamps
    end
  end
end
