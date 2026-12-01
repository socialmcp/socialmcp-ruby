# frozen_string_literal: true

# Put a thread in your next open posting slot.
require "socialmcp"

client = SocialMCP::Client.new
post = client.posts.create(
  parts: [
    { text: "Three things we learned shipping our first 100 releases 🧵" },
    { text: "1. Small releases are easier to roll back." },
    { text: "2. Changelogs are marketing. Write them for people." },
    { text: "3. Post about every release. Nobody sees the ones you don't." }
  ],
  posting_time: "next"
)
puts "Queued for #{post.scheduled_at}"
