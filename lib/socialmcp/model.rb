# frozen_string_literal: true

module SocialMCP
  # An object the API returned. Read fields with snake_case methods (+post.scheduled_at+) or
  # with +[]+ (+post[:scheduled_at]+, +post["scheduledAt"]+). Fields this gem doesn't know yet
  # work the same way, so a newer API never breaks your code.
  class Model
    class << self
      # @api private
      def field_types
        @field_types ||= superclass.respond_to?(:field_types) ? superclass.field_types.dup : {}
      end

      # @api private
      # Declares readers. A class nests that model: a Hash becomes one, an Array of Hashes many.
      def fields(*names, **nested)
        names.each { |n| field_types[n] = nil }
        field_types.merge!(nested)
        (names + nested.keys).each { |name| define_method(name) { self[name] } }
      end
    end

    # @param data [Hash] the JSON object as parsed (camelCase String keys)
    def initialize(data = {})
      raise Error, "SocialMCP's answer isn't a JSON object: #{data.to_json[0, 200]}" unless data.is_a?(Hash)

      @data = {}
      @keys = {}
      data.each do |key, value|
        key = key.to_s
        snake = Util.underscore(key)
        @keys[snake] = key
        @data[key] = wrap(value, self.class.field_types[snake.to_sym] || Model)
      end
    end

    # A field by its snake_case or camelCase name, as a Symbol or String. nil when absent.
    def [](name)
      @data[resolve(name)]
    end

    # Whether the API sent this field.
    def key?(name)
      @data.key?(resolve(name))
    end
    alias has_key? key?

    # The field names, snake_case.
    # @return [Array<Symbol>]
    def keys
      @keys.keys.map(&:to_sym)
    end

    def dig(name, *rest)
      value = self[name]
      rest.empty? || value.nil? ? value : value.dig(*rest)
    end

    # A plain Hash with snake_case Symbol keys, all the way down.
    def to_h
      @data.each_with_object({}) do |(key, value), out|
        out[Util.underscore(key).to_sym] = plain(value)
      end
    end
    alias to_hash to_h

    # The object as the API sent it (camelCase keys).
    def to_json(*args)
      raw.to_json(*args)
    end

    # @api private
    def raw
      @data.transform_values { |v| unwrap(v) }
    end

    def ==(other)
      other.is_a?(Model) && other.raw == raw
    end
    alias eql? ==

    def hash
      raw.hash
    end

    def inspect
      "#<#{self.class.name} #{to_h.inspect}>"
    end
    alias to_s inspect

    def method_missing(name, *args, &block)
      str = name.to_s
      if args.empty? && block.nil?
        return self[str] if @keys.key?(str)
        return self[str.chomp("?")] ? true : false if str.end_with?("?") && @keys.key?(str.chomp("?"))
      end
      super
    end

    def respond_to_missing?(name, include_private = false)
      str = name.to_s
      @keys.key?(str) || (str.end_with?("?") && @keys.key?(str.chomp("?"))) || super
    end

    private

    def resolve(name)
      name = name.to_s
      @keys[name] || @keys[Util.underscore(name)] || name
    end

    def wrap(value, klass)
      case value
      when Hash then klass.new(value)
      when Array then value.map { |v| wrap(v, klass) }
      else value
      end
    end

    def plain(value)
      case value
      when Model then value.to_h
      when Array then value.map { |v| plain(v) }
      else value
      end
    end

    def unwrap(value)
      case value
      when Model then value.raw
      when Array then value.map { |v| unwrap(v) }
      else value
      end
    end
  end
end
