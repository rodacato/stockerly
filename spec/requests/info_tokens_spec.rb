require "rails_helper"

# D136: the `info` family repeated `primary` exactly in both themes, so the name is retired.
RSpec.describe "The retired info token family" do
  it "defines no info token in either theme" do
    css = Rails.root.join("app/assets/tailwind/application.css").read

    expect(css).not_to include("--color-info")
  end
end
