# frozen_string_literal: true

class AiAskRun < ApplicationRecord
  STATUSES = %w[pending queued running completed failed].freeze

  belongs_to :wedding

  validates :user_id, :question, :status, presence: true
  validates :status, inclusion: { in: STATUSES }
end