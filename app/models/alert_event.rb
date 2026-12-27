# What a rule once announced. Kept with its rows, like AlertRule.
class AlertEvent < ApplicationRecord
  belongs_to :alert_rule, optional: true
  belongs_to :user
end
