# frozen_string_literal: true

module Proving
  module Async
    # ===========================================================================
    # Proving::Async::MustersController — a request that starts a chain of jobs
    # ===========================================================================
    #
    # POST /proving/async/musters calls Proving::Async::CallBanners::Service.
    # Its events enqueue jobs, and those jobs enqueue more. The request id is
    # the correlation id of all of it, and the house in X-House-Id is the
    # actor, because config.default_context runs around the action and every
    # job carries the context it was enqueued in.
    #
    # POST /proving/async/heralds enqueues a herald with call_async and answers
    # at once, with the job's id.
    #
    # Features exercised:
    #   - config.default_context around an action whose work goes on in jobs
    #   - call_async from a controller, with a record as the argument
    #   - an error! (an attainted house) answered by ApiController's rescue_from
    class MustersController < ApiController
      def create
        call_service(CallBanners::Service, muster_params) do |on|
          on.complete { |data| render json: { muster: data.as_json }, status: :accepted }
        end
      end

      def herald
        job = Herald::Service.call_async(house: House.find(params[:house_id]), onward: params[:onward].to_i)

        render json: { job_id: job.job_id }, status: :accepted
      end

      private

      def muster_params
        {
          house_id: params[:house_id]&.to_i,
          swords: params[:swords]&.to_i,
          proclaimed: params.fetch(:proclaimed, true) != false
        }
      end
    end
  end
end
