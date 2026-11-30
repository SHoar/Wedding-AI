# frozen_string_literal: true

FactoryBot.define do
  factory :ai_ask_run do
    association :wedding
    user_id { SecureRandom.uuid }
    question { Faker::Lorem.question }
    status { "pending" }
  end
end