# frozen_string_literal: true

class JwtAuthenticator
  class InvalidToken < StandardError; end

  def self.decode!(token)
    secret = ENV.fetch("JWT_SECRET")
    payload, = JWT.decode(token, secret, true, algorithm: "HS256")
    {
      user_id: payload.fetch("sub"),
      wedding_ids: Array(payload["wedding_ids"]).map(&:to_i),
      roles: Array(payload["roles"]).map(&:to_s),
    }
  rescue KeyError, JWT::DecodeError => e
    raise InvalidToken, e.message
  end
end