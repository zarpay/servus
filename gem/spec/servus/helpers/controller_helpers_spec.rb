# frozen_string_literal: true

# spec/helpers/controller_helpers_spec.rb

require 'spec_helper'
require 'action_controller'
require 'servus/helpers/controller_helpers'

RSpec.describe Servus::Helpers::ControllerHelpers do
  # Create a test controller class that includes the controller helpers
  controller_class = Class.new(ActionController::Base) do
    include Servus::Helpers::ControllerHelpers

    attr_reader :rendered

    # Stub `render` to capture what would be rendered
    def render(options)
      @rendered = options
    end
  end

  let(:controller) { controller_class.new }

  let(:fake_service_success) do
    Class.new do
      def self.call(**)
        Servus::Response.new(data: { hello: 'world' })
      end
    end
  end

  let(:error) { Servus::Errors.build(:account_frozen, data: { account_id: 7 }) }

  let(:rendered_error) do
    {
      json: {
        error: { code: :account_frozen, kind: :conflict, message: 'Account is frozen', data: { account_id: 7 } }
      },
      status: 409
    }
  end

  let(:fake_service_failure) do
    response = Servus::Response.new(error: error)
    Class.new do
      define_singleton_method(:call) { |**_args| response }
    end
  end

  describe '#run_service' do
    it 'does not render error if result is successful' do
      controller.run_service(fake_service_success, {})

      expect(controller.instance_variable_get(:@result).error).to be_nil
      expect(controller.instance_variable_get(:@result).success?).to be true
      expect(controller.instance_variable_get(:@result).data).to eq({ hello: 'world' })

      expect(controller.instance_variable_get(:@rendered)).to be_nil
    end

    it 'renders error if result is not successful' do
      controller.run_service(fake_service_failure, {})

      expect(controller.instance_variable_get(:@result).error).to eq(error)
      expect(controller.instance_variable_get(:@result).success?).to be false
      expect(controller.instance_variable_get(:@result).data).to be_nil

      expect(controller.instance_variable_get(:@rendered)).to eq(rendered_error)
    end
  end

  describe '#render_service_error' do
    it "renders the error's to_h with the status of its kind" do
      controller.render_service_error(error)

      expect(controller.instance_variable_get(:@rendered)).to eq(rendered_error)
    end

    it 'takes the status from the kind of an ad-hoc failure' do
      controller.render_service_error(Servus::Errors.build(kind: :not_found, message: 'No such account'))

      expect(controller.instance_variable_get(:@rendered)).to eq(
        json: { error: { code: :not_found, kind: :not_found, message: 'No such account', data: nil } },
        status: 404
      )
    end
  end
end
