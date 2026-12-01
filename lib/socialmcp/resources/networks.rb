# frozen_string_literal: true

module SocialMCP
  module Resources
    class Networks < Base
      # Networks you can post to, with their character and image limits.
      # @return [Array<NetworkInfo>]
      def list(request_options: {})
        res = request(:get, "/networks", request_options: request_options)
        list_of(res, "networks").map { |n| NetworkInfo.new(n) }
      end
    end
  end
end
