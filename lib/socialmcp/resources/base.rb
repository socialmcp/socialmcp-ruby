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

      def escape(id)
        URI.encode_www_form_component(id.to_s).gsub("+", "%20")
      end
    end
  end
end
