# frozen_string_literal: true

module IronBank
  # ===========================================================================
  # IronBank::LoansController — the arguments of call_service
  # ===========================================================================
  #
  # Features exercised:
  #   - call_service with no params
  #   - call_service given permitted params as they are
  #   - on.decline naming several declines in one handler
  #
  # ---------------------------------------------------------------------------
  # What call_service takes
  # ---------------------------------------------------------------------------
  #
  # The second argument is the service's keyword arguments. It may be a Hash
  # or ActionController::Parameters, with String or Symbol keys: call_service
  # turns either into keywords. So `params.permit(...)` goes straight in, and
  # the service's arguments schema does the checking a controller would
  # otherwise do by hand.
  #
  # A service that takes nothing is called with the class alone.
  class LoansController < ApiController
    # GET /iron_bank/terms
    def terms
      render json: { terms: call_service(IronBank::Terms::Service).as_json }
    end

    # POST /iron_bank/loans
    #
    # One handler for two declines. A handler given several names runs for a
    # decline that matches any of them; each name is a full code or a group.
    def create
      call_service(IronBank::Loans::Request::Service, loan_params) do |on|
        on.complete { |loan| render json: { loan: loan.as_json }, status: :created }

        on.decline(:"iron_bank.loans.declined", :"iron_bank.frozen") do |reason|
          render json: { refused: reason.message, by: "Iron Bank of Braavos" }, status: :payment_required
        end
      end
    end

    private

    def loan_params
      params.permit(:house, :amount, :plea)
    end
  end
end
