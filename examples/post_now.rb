# frozen_string_literal: true

# ruby examples/post_now.rb "Shipped dark mode today"
require "socialmcp"

client = SocialMCP::Client.new
post = client.posts.create(text: ARGV[0] || "Hello from the SocialMCP Ruby SDK 👋")
post.targets.each { |t| puts "#{t.network} (#{t.account}): #{t.status}" }
