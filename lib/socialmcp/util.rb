# frozen_string_literal: true

module SocialMCP
  # @api private
  module Util
    # Keys whose own keys are ids (account ids), not field names: they are sent as given.
    ID_KEYED = %w[tiktok].freeze
    # Keys the API takes as a value or not at all: nil means "not set", so they are left out.
    OMIT_NIL = %w[article cover].freeze

    module_function

    def camelize(key)
      key.to_s.gsub(/_([a-z\d])/) { Regexp.last_match(1).upcase }
    end

    def underscore(key)
      key.to_s.gsub(/([a-z\d])([A-Z])/, '\1_\2').gsub(/([A-Z]+)([A-Z][a-z])/, '\1_\2').downcase
    end

    # Ruby params -> JSON on the wire: Symbol keys become camelCase (String keys are sent as
    # given), times become ISO 8601, models become hashes. nil stays null (it means something
    # in some fields, e.g. default_networks), except for an article and its cover, which are left out.
    def to_wire(value, keep_keys: false)
      case value
      when Model then to_wire(value.to_h, keep_keys: keep_keys)
      when Hash
        value.each_with_object({}) do |(k, v), out|
          name = k.is_a?(Symbol) && !keep_keys ? camelize(k) : k.to_s
          next if v.nil? && !keep_keys && OMIT_NIL.include?(name)

          out[name] = to_wire(v, keep_keys: ID_KEYED.include?(name))
        end
      when Array then value.map { |v| to_wire(v) }
      when String, Numeric, TrueClass, FalseClass, NilClass then value
      when Symbol then value.to_s
      else time?(value) ? iso8601(value) : value
      end
    end

    def time?(value)
      !value.is_a?(String) && value.respond_to?(:to_time)
    end

    # A Time, DateTime, Date or ActiveSupport::TimeWithZone as ISO 8601 (UTC, milliseconds);
    # a String as given.
    def iso8601(value)
      return value if value.nil? || value.is_a?(String)

      value.to_time.utc.iso8601(3)
    end
  end
end
