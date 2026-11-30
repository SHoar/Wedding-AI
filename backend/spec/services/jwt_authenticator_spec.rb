# frozen_string_literal: true

require "spec_helper"
require "time"
require "jwt"

ENV["JWT_SECRET"] ||= "test-secret"
require_relative "../../app/services/jwt_authenticator"

RSpec.describe JwtAuthenticator do
  let(:secret) { "test-secret" }

  before { stub_const("ENV", ENV.to_hash.merge("JWT_SECRET" => secret)) }

  it "decodes a valid token" do
    token = JWT.encode({ "sub" => "u1", "wedding_ids" => [1], "roles" => ["member"], "exp" => Time.now.to_i + 86_400 }, secret, "HS256")
    payload = described_class.decode!(token)
    expect(payload[:user_id]).to eq("u1")
    expect(payload[:wedding_ids]).to eq([1])
  end

  it "raises on invalid token" do
    expect { described_class.decode!("nope") }.to raise_error(JwtAuthenticator::InvalidToken)
  end
end