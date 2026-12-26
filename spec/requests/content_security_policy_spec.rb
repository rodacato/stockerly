require "rails_helper"

RSpec.describe "Content Security Policy", type: :request do
  subject(:directives) do
    get login_path
    response.headers["content-security-policy"].split(";").map(&:strip)
  end

  def directive(name)
    directives.find { |d| d.start_with?("#{name} ") }
  end

  it "loads styles, fonts and data from the instance alone" do
    expect(directive("font-src")).to eq("font-src 'self'")
    expect(directive("connect-src")).to eq("connect-src 'self'")
    expect(directive("style-src")).to eq("style-src 'self' 'unsafe-inline'")
  end

  it "serves the text font itself" do
    get login_path
    font = response.body[%r{/assets/archivo-latin-\h+\.woff2}]

    get font
    expect(response).to have_http_status(:ok)
  end
end
