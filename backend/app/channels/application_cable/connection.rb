# frozen_string_literal: true

module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_auth

    def connect
      token = request.params[:token].presence
      reject_unauthorized_connection if token.blank?

      self.current_auth = JwtAuthenticator.decode!(token)
    rescue JwtAuthenticator::InvalidToken
      reject_unauthorized_connection
    end
  end
end