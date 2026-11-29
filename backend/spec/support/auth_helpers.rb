# frozen_string_literal: true

module AuthHelpers
  def auth_headers(wedding_ids:, user_id: "user-1", secret: ENV.fetch("JWT_SECRET", "test-secret"))
    token = JWT.encode(
      { "sub" => user_id, "wedding_ids" => wedding_ids, "roles" => ["member"], "exp" => 1.day.from_now.to_i },
      secret,
      "HS256"
    )
    { "Authorization" => "Bearer #{token}" }
  end
end