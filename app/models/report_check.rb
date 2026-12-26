# When a company's reports were last looked for, and which ones its risks were read from.
class ReportCheck < ApplicationRecord
  belongs_to :asset
end
