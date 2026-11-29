# frozen_string_literal: true

require "rails_helper"

RSpec.describe AiAskRun, type: :model do
  subject { build(:ai_ask_run) }

  describe "constants" do
    it "defines allowed statuses" do
      expect(AiAskRun::STATUSES).to match_array(%w[pending queued running completed failed])
    end
  end

  describe "associations" do
    it { is_expected.to belong_to(:wedding) }
  end

  describe "validations" do
    it { is_expected.to validate_presence_of(:user_id) }
    it { is_expected.to validate_presence_of(:question) }
    it { is_expected.to validate_presence_of(:status) }
    it { is_expected.to validate_inclusion_of(:status).in_array(AiAskRun::STATUSES) }
  end
end