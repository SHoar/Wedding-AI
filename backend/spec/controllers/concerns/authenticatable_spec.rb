# frozen_string_literal: true

require "spec_helper"
require "action_controller"
require "active_support/all"
require_relative "../../../app/controllers/concerns/authenticatable"

RSpec.describe Authenticatable do
  let(:controller) do
    Class.new(ActionController::API) do
      include Authenticatable
    end.new
  end

  describe "#assert_wedding_access!" do
    it "renders unauthorized when current_auth is nil" do
      allow(controller).to receive(:render)

      controller.assert_wedding_access!(1)

      expect(controller).to have_received(:render).with(
        json: { error: "unauthorized" },
        status: :unauthorized
      )
    end

    it "renders forbidden when wedding_id is not in current_auth" do
      controller.instance_variable_set(:@current_auth, { wedding_ids: [2], user_id: "u1" })
      allow(controller).to receive(:render)

      controller.assert_wedding_access!(1)

      expect(controller).to have_received(:render).with(
        json: { error: "forbidden" },
        status: :forbidden
      )
    end

    it "does not render when wedding_id is allowed" do
      controller.instance_variable_set(:@current_auth, { wedding_ids: [1], user_id: "u1" })
      allow(controller).to receive(:render)

      controller.assert_wedding_access!(1)

      expect(controller).not_to have_received(:render)
    end
  end
end