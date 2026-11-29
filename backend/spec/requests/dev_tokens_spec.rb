# frozen_string_literal: true

require "rails_helper"

RSpec.describe "POST /api/dev/token", type: :request do
  let!(:wedding) { create(:wedding) }

  it "mints a JWT in development" do
    allow(Rails.env).to receive(:development?).and_return(true)

    post "/api/dev/token", params: { wedding_id: wedding.id }, as: :json

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body["token"]).to be_present
    expect(body["wedding_id"]).to eq(wedding.id)

    payload, = JWT.decode(
      body["token"],
      ENV.fetch("JWT_SECRET", "test-secret"),
      true,
      algorithm: "HS256"
    )
    expect(payload["wedding_ids"]).to eq([wedding.id])
  end

  it "returns 404 outside development" do
    post "/api/dev/token", params: { wedding_id: wedding.id }, as: :json

    expect(response).to have_http_status(:not_found)
  end
end