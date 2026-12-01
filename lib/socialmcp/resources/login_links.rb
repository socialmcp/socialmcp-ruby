# frozen_string_literal: true

module SocialMCP
  module Resources
    class LoginLinks < Base
      # A single-use link (10 minutes) that opens the dashboard already signed in.
      # @param path [String, nil] /app, /app?post={id} or /app/settings
      # @return [Link]
      def create(path: nil, request_options: {})
        body = path.nil? ? {} : { path: path }
        Link.new(request(:post, "/login-links", body: body, request_options: request_options))
      end
    end
  end
end
