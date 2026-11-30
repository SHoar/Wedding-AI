# frozen_string_literal: true

module AuthHelpers
  def jwt_token(user_id: "user-1", wedding_ids:, roles: ["member"], secret: ENV.fetch("JWT_SECRET", "test-secret"))
    JWT.encode(
      { "sub" => user_id, "wedding_ids" => wedding_ids, "roles" => roles, "exp" => 1.day.from_now.to_i },
      secret,
      "HS256"
    )
  end

  def auth_headers(wedding_ids:, user_id: "user-1", secret: ENV.fetch("JWT_SECRET", "test-secret"))
    { "Authorization" => "Bearer #{jwt_token(user_id: user_id, wedding_ids: wedding_ids, secret: secret)}" }
  end
end