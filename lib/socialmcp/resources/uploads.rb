# frozen_string_literal: true

module SocialMCP
  module Resources
    class Uploads < Base
      # Start a video upload. Most people want media.upload, which does the whole thing.
      # @param size [Integer] bytes
      # @return [Upload]
      def create(size:, alt: nil, request_options: {})
        body = { size: size }
        body[:alt] = alt unless alt.nil?
        Upload.new(request(:post, "/uploads", body: body, request_options: request_options))
      end
    end
  end
end
