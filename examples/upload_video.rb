# frozen_string_literal: true

# ruby examples/upload_video.rb ./demo.mp4 "A 30-second demo"
require "socialmcp"

file, alt = ARGV
client = SocialMCP::Client.new
video = client.media.upload(file, alt: alt)
post = client.posts.create(parts: [{ text: "New feature, quick demo 👇", media_ids: [video.id] }], posting_time: "next")
puts "Scheduled #{post.id} for #{post.scheduled_at}"
