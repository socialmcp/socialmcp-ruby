# frozen_string_literal: true

module SocialMCP
  module Resources
    class Settings < Base
      # Your posting settings.
      # @return [SocialMCP::Settings]
      def get(request_options: {})
        SocialMCP::Settings.new(request(:get, "/settings", request_options: request_options))
      end

      # Change posting settings. Only the fields you pass change.
      #
      #   client.settings.update(timezone: "Europe/Berlin", late_policy: "2h")
      #
      # @param patch [Hash] timezone, locale, late_policy, linkedin_threads, default_networks, approval_mode
      # @return [SocialMCP::Settings]
      def update(request_options: {}, **patch)
        SocialMCP::Settings.new(request(:patch, "/settings", body: patch, request_options: request_options))
      end
    end
  end
end
