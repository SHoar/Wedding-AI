# frozen_string_literal: true

module Authenticatable
  extend ActiveSupport::Concern

  def authenticate_jwt!
    header = request.headers["Authorization"].to_s
    token = header.delete_prefix("Bearer ").strip
    raise JwtAuthenticator::InvalidToken, "missing" if token.blank?

    @current_auth = JwtAuthenticator.decode!(token)
  rescue JwtAuthenticator::InvalidToken
    render json: { error: "unauthorized" }, status: :unauthorized
  end

  def current_auth
    @current_auth
  end

  def assert_wedding_access!(wedding_id)
    if current_auth.blank?
      render json: { error: "unauthorized" }, status: :unauthorized
      return
    end

    id = wedding_id.to_i
    return if current_auth[:wedding_ids].include?(id)

    render json: { error: "forbidden" }, status: :forbidden
  end
end