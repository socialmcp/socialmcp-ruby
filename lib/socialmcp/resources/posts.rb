# frozen_string_literal: true

module SocialMCP
  module Resources
    class Posts < Base
      # Post now, schedule, or put the post in your next posting slot. Length and limits are checked
      # for every network before it's accepted. Safe to retry: an idempotency key is generated when
      # you don't pass one, and sent again on every retry.
      #
      #   client.posts.create(text: "Shipped dark mode today", networks: %w[x linkedin])
      #   client.posts.create(parts: [{ text: "1/2" }, { text: "2/2" }], posting_time: "next")
      #   client.posts.create(article: { title: "How we did it" }, text: "## Why\n\nIt was **slow**.", networks: %w[x])
      #
      # With +article+ ({ title:, cover: }, cover optional) the text is published as an X Article with
      # that title: the text is its body in Markdown. A part can have +article+ too, in +parts+ and
      # +overrides+.
      #
      # @param params [Hash] text, article, parts, networks, accounts, scheduled_at, posting_time, overrides,
      #   idempotency_key, tiktok
      # @return [CreatedPost]
      def create(request_options: {}, **params)
        given = %i[idempotency_key idempotencyKey].any? { |k| params[k] } || params.key?("idempotencyKey")
        params[:idempotency_key] = SecureRandom.uuid unless given
        CreatedPost.new(request(:post, "/posts", body: params, request_options: request_options))
      end

      # One page of posts. Newest first; with +from+ (a calendar range), earliest first; with
      # +updated_since+, the least recently changed first.
      #
      # @param status [String, Array<String>, nil] e.g. "scheduled" or %w[failed missed]
      # @param updated_since [Time, DateTime, String, nil] only posts changed (edited, moved, published,
      #   failed...) at or after this time. Pass the updated_at of the last post you saw.
      # @param limit [Integer, nil] 1-500
      # @return [PostPage]
      def list(from: nil, to: nil, updated_since: nil, status: nil, limit: nil, cursor: nil, request_options: {})
        query = {
          from: Util.iso8601(from),
          to: Util.iso8601(to),
          updatedSince: Util.iso8601(updated_since),
          status: status.is_a?(Array) ? status.join(",") : status&.to_s,
          limit: limit,
          cursor: cursor
        }
        res = request(:get, "/posts", query: query, request_options: request_options)
        list_of(res, "posts")
        PostPage.new(res)
      end

      # Every post matching the filters, fetching pages only as you go.
      #
      #   client.posts.list_all(status: %w[failed missed]).each { |post| client.posts.retry(post.id) }
      #   client.posts.list_all.first(10)
      #   client.posts.list_all(updated_since: last_check).each { |post| puts "#{post.id}: #{post.status}" }
      #
      # @return [Enumerator<Post>] (or yields each post when given a block)
      def list_all(request_options: {}, **params, &block)
        enum = Enumerator.new do |yielder|
          cursor = nil
          loop do
            page = list(**params, cursor: cursor, request_options: request_options)
            page.posts.each { |post| yielder << post }
            cursor = page.next_cursor
            break if cursor.nil? || cursor.empty?
          end
        end
        return enum.each(&block) if block

        enum
      end

      # A post and its result on each network.
      # @return [Post]
      def get(id, request_options: {})
        Post.new(request(:get, "/posts/#{escape(id)}", request_options: request_options))
      end

      # Edit or reschedule a post that hasn't gone out. New +text+ keeps an Article's title and cover;
      # to change those, send +parts+ with +article+.
      # @param patch [Hash] text, parts, scheduled_at, posting_time, overrides, tiktok
      # @return [Post]
      def update(id, request_options: {}, **patch)
        Post.new(request(:patch, "/posts/#{escape(id)}", body: patch, request_options: request_options))
      end

      # Remove a post from your calendar. With from_networks: true, also delete what already went out.
      # @return [DeletedPost]
      def delete(id, from_networks: nil, request_options: {})
        query = { fromNetworks: from_networks&.to_s }
        DeletedPost.new(request(:delete, "/posts/#{escape(id)}", query: query, request_options: request_options))
      end

      # Cancel what hasn't gone out yet.
      # @return [Post]
      def cancel(id, request_options: {})
        Post.new(request(:post, "/posts/#{escape(id)}/cancel", request_options: request_options))
      end

      # Post failed or missed networks now.
      # @return [Post]
      def retry(id, request_options: {})
        Post.new(request(:post, "/posts/#{escape(id)}/retry", request_options: request_options))
      end
    end
  end
end
