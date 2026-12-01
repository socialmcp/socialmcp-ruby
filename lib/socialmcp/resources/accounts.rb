# frozen_string_literal: true

module SocialMCP
  module Resources
    class Accounts < Base
      # Your connected social accounts.
      # @return [Array<Account>]
      def list(request_options: {})
        list_of(request(:get, "/accounts", request_options: request_options), "accounts").map { |a| Account.new(a) }
      end

      # Change an account's settings.
      #
      #   client.accounts.update("acc_123", x_long_posts: "on")
      #
      # @return [Account]
      def update(id, request_options: {}, **patch)
        Account.new(request(:patch, "/accounts/#{escape(id)}", body: patch, request_options: request_options))
      end

      # A single-use link (10 minutes) that opens the dashboard to connect an account on this network.
      # @param network [String, Symbol] e.g. "linkedin"
      # @return [Link]
      def connect(network, request_options: {})
        Link.new(request(:post, "/accounts/connect", body: { network: network.to_s }, request_options: request_options))
      end
    end
  end
end
