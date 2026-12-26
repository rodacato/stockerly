class AlertPreference < ApplicationRecord
  belongs_to :user

  # True for the one run that gets to send the day's summary, however many start.
  def claim_brief(day)
    self.class.where(id: id).where("brief_sent_on IS NULL OR brief_sent_on < ?", day).update_all(brief_sent_on: day) == 1 # rubocop:disable Rails/SkipsModelValidations -- one atomic claim, no validation applies
  end

  def release_brief = self.class.where(id: id).update_all(brief_sent_on: nil) # rubocop:disable Rails/SkipsModelValidations -- undoes the claim above
end
