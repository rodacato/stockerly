# The switch now also shares what the owner wrote. It was turned on for the holdings only,
# so it is turned off once and the owner decides again with the new text in front.
class AskAgainBeforeSharingDecisions < ActiveRecord::Migration[8.1]
  def up
    execute "UPDATE integrations SET settings = settings - 'read_holdings' WHERE provider_name = 'Asistente'"
  end

  def down; end
end
