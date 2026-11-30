# frozen_string_literal: true

require "rails_helper"

RSpec.describe ApplicationCable::Connection, type: :channel do
  let(:wedding) { create(:wedding) }

  context "with a valid token" do
    it "connects and exposes decoded auth" do
      connect "/cable", params: { token: jwt_token(wedding_ids: [wedding.id]) }

      expect(connection.current_auth[:user_id]).to eq("user-1")
      expect(connection.current_auth[:wedding_ids]).to eq([wedding.id])
    end
  end

  context "without a token" do
    it "rejects the connection" do
      expect { connect "/cable" }.to have_rejected_connection
    end
  end

  context "with an invalid token" do
    it "rejects the connection" do
      expect { connect "/cable", params: { token: "not-a-jwt" } }.to have_rejected_connection
    end
  end
end