# frozen_string_literal: true

module SocialMCP
  module Resources
    # @api private
    class Base
      def initialize(client)
        @client = client
      end

      private

      def request(method, path, request_options: {}, **args)
        @client.request(method, path, options: request_options, **args)
      end

      # The list a response must have. A missing one (a proxy page, an old server) is an error, not an
      # empty list.
      def list_of(response, key)
        list = response[key] if response.is_a?(Hash)
        raise Error, "SocialMCP's answer has no #{key} list." unless list.is_a?(Array)

        list
      end

      def escape(id)
        URI.encode_www_form_component(id.to_s).gsub("+", "%20")
      end
    end
  end
end
