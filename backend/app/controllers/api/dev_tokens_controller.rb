# frozen_string_literal: true

module Api
  class DevTokensController < BaseController
    def create
      unless Rails.env.development?
        return head :not_found
      end

      wedding_id = params.fetch(:wedding_id).to_i
      wedding = Wedding.find(wedding_id)

      secret = ENV.fetch("JWT_SECRET")
      token = JWT.encode(
        {
          "sub" => "dev-user",
          "wedding_ids" => [wedding.id],
          "roles" => ["member"],
          "exp" => 7.days.from_now.to_i,
        },
        secret,
        "HS256"
      )

      render json: { token: token, wedding_id: wedding.id }
    end
  end
end