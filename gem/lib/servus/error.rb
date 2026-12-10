# frozen_string_literal: true

module Servus
  # What went wrong when a service fails: a stable +code+, the +kind+ of
  # failure it is, a message for people and optional structured +data+.
  #
  # It is a value, not an exception, and it knows nothing about HTTP.
  #
  # @example
  #   result = Treasury::TransferGold::Service.call(**params)
  #   result.error.code    # => :"treasury.insufficient_funds"
  #   result.error.kind    # => :unprocessable
  #   result.error.message # => "Only 10 gold dragons available"
  #   result.error.data    # => #<DataObject available: 10>
  class Error
    # @return [Symbol] the full catalog code
    attr_reader :code

    # @return [Symbol] the broad category, such as +:not_found+ or +:unprocessable+
    attr_reader :kind

    # @return [Servus::Support::DataObject, Object, nil] structured detail
    attr_reader :data

    # @return [Servus::Errors::Entry, nil] the catalog entry the code names
    attr_reader :entry

    # @return [Exception, nil] the exception +rescue_from+ turned into this error
    attr_reader :cause

    # @param code [Symbol]
    # @param kind [Symbol]
    # @param message [String, nil] overrides the catalog's message
    # @param data [Object, nil]
    # @param entry [Servus::Errors::Entry, nil]
    # @param cause [Exception, nil]
    # rubocop:disable-next Metrics/ParameterLists
    def initialize(code:, kind:, message: nil, data: nil, entry: nil, cause: nil)
      @code    = code.to_sym
      @kind    = kind.to_sym
      @message = message
      @data    = Support::DataObject.wrap(data)
      @entry   = entry
      @cause   = cause
    end

    # The message, resolved when read so it follows the reader's locale.
    #
    # In order: the message given where the failure was made, the I18n key
    # +servus.errors.<code>+, the catalog entry's message, and last the
    # kind in words. The entry's description is for the team and is never used.
    # Catalog and I18n messages are interpolated with the error's data.
    #
    # @return [String]
    def message
      @message || Errors::Message.for(self)
    end

    # Whether this error has the code +name+, or sits in the group +name+;
    # or, given +kind:+, whether it is of that kind.
    #
    # @param name [Symbol, String, nil] a full code, or a group
    # @param kind [Symbol, String, nil]
    # @return [Boolean]
    # @raise [Servus::Errors::UnknownCodeError] for a name that is neither a code nor a group
    # @raise [ArgumentError] for an unknown kind, or for both or neither of +name+ and +kind:+
    #
    # @example
    #   error.code                                # => :"payments.card.declined"
    #   error.matches?(:"payments.card.declined") # => true, the code
    #   error.matches?(:"payments.card")          # => true, a group
    #   error.matches?(kind: :payment_required)   # => true, the kind
    def matches?(name = nil, kind: nil)
      given_name = !name.nil?
      given_kind = !kind.nil?
      if given_name == given_kind
        raise ArgumentError, 'matches? takes a code or group, or kind:, and not both'
      end

      return self.kind == Errors.verify_kind!(kind) if kind

      name = Errors.verify_name!(name)
      return true if code == name

      group_prefix = "#{name}."
      code.to_s.start_with?(group_prefix)
    end

    # What a client is told. The catalog's description is never included.
    #
    # @return [Hash] with +:code+, +:kind+, +:message+ and +:data+
    def to_h
      { code: code, kind: kind, message: message, data: plain_data }
    end

    # @return [Hash]
    def as_json(*)
      to_h.as_json
    end

    # @return [String]
    def to_s
      "#{code}: #{message}"
    end

    # @return [String]
    def inspect
      "#<#{self.class} #{code} (#{kind}) #{message.inspect}>"
    end

    # A copy of this error with +cause+ as its cause.
    #
    # @api private
    # @param cause [Exception]
    # @return [Servus::Error]
    def with_cause(cause)
      self.class.new(
        code: code,
        kind: kind,
        message: @message,
        data: plain_data,
        entry: entry,
        cause: cause
      )
    end

    private

    # {#data} without its {Servus::Support::DataObject} wrapper.
    def plain_data
      data.is_a?(Support::DataObject) ? data.to_h : data
    end
  end
end
