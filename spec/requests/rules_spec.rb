require("rails_helper")

RSpec.describe("Rules pages", { :type => :request }) do
  it "shows the basics without signing in" do
    get("/rules")
    expect(response).to(have_http_status(200))
    expect(response.body).to(include("the basics"))
    expect(response.body).to(include("/rules/full"))
  end

  it "shows the full rules without signing in" do
    get("/rules/full")
    expect(response).to(have_http_status(200))
    expect(response.body).to(include("the full rules"))
  end
end
