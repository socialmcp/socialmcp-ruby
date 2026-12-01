# frozen_string_literal: true

module SocialMCP
  module Resources
    class PostingTimes < Base
      # Set your posting slots on some accounts (all connected accounts when none are given).
      # An empty list turns them off.
      #
      #   client.posting_times.set(times: [{ time: "09:00", days: %w[mon tue wed thu fri] }])
      #
      # @return [PostingTimesResult]
      def set(times:, accounts: nil, request_options: {})
        body = { times: times }
        body[:accounts] = accounts unless accounts.nil?
        PostingTimesResult.new(request(:put, "/posting-times", body: body, request_options: request_options))
      end

      # Upcoming posting slots with no post yet, each with the accounts it is open on. Up to about
      # two months at a time.
      # @param from [Time, String]
      # @param to [Time, String]
      # @return [Array<OpenPostingTime>]
      def open(from:, to:, request_options: {})
        query = { from: Util.iso8601(from), to: Util.iso8601(to) }
        res = request(:get, "/posting-times/open", query: query, request_options: request_options)
        list_of(res, "open").map { |t| OpenPostingTime.new(t) }
      end

      # The next open slot of each account, as posts.create(posting_time: "next") would use them.
      # Nothing is saved.
      # @param accounts [Array<String>] account ids
      # @return [Array<OpenPostingTime>]
      def next(accounts:, units: nil, request_options: {})
        query = { accounts: Array(accounts).join(","), units: units }
        res = request(:get, "/posting-times/next", query: query, request_options: request_options)
        list_of(res, "next").map { |t| OpenPostingTime.new(t) }
      end
    end
  end
end
