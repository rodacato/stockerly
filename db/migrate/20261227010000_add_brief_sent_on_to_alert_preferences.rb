class AddBriefSentOnToAlertPreferences < ActiveRecord::Migration[8.1]
  def change
    add_column :alert_preferences, :brief_sent_on, :date
  end
end
