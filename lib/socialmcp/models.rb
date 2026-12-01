# frozen_string_literal: true

module SocialMCP
  # A network you can post to, with its limits.
  class NetworkInfo < Model
    fields :id, :name, :character_limit, :threads, :max_images
  end

  # Your posting settings.
  class Settings < Model
    fields :timezone, :locale, :late_policy, :linkedin_threads, :default_networks, :approval_mode
  end

  # A posting slot: a time of day (24-hour, in your timezone) on some days of the week.
  class PostingTime < Model
    fields :time, :days
  end

  # A connected social account.
  class Account < Model
    fields :id, :network, :username, :display_name, :avatar_url, :status, :token_expires_at,
           :connected_at, :x, posting_times: PostingTime
  end

  # A single-use link (10 minutes).
  class Link < Model
    fields :url, :expires_at
  end

  # An open posting slot and the accounts it is open on.
  class OpenPostingTime < Model
    fields :at, :account_ids
  end

  # One post in a thread (or the only one).
  class Part < Model
    fields :text, :media_ids
  end

  # A post's result on one account.
  class Target < Model
    fields :id, :account_id, :network, :account, :status, :tiktok, :url, :parts_published, :error,
           :attempts, :next_attempt_at, :published_at, parts: Part
  end

  # A post and its result on each network. +updated_at+ is the last time anything about it changed
  # (edited, moved, published, failed...). +created_via+ is where it was made: api, mcp, dashboard,
  # cli, n8n, make...
  class Post < Model
    fields :id, :status, :kind, :scheduled_at, :slot_at, :split_from, :published_at, :updated_at, :created_via,
           :created_by_agent, :needs_approval, parts: Part, targets: Target
  end

  # What posts.create returns: the post, plus any posts split off it.
  class CreatedPost < Post
    fields also_created: Post
  end

  # One page of posts.
  class PostPage < Model
    fields :next_cursor, posts: Post
  end

  # A copy of a post on a network.
  class LiveCopy < Model
    fields :network, :account_id, :url
  end

  # What posts.delete returns.
  class DeletedPost < Model
    fields :deleted, deleted_from: LiveCopy, still_live: LiveCopy
  end

  # An uploaded image or video. Use its id in a part's media_ids.
  class Media < Model
    fields :id, :mime, :size, :alt, :duration_seconds, :width, :height, :frame_rate, :video_codec,
           :audio_codec
  end

  # A started video upload (see Media#upload, which does the whole thing).
  class Upload < Model
    fields :id, :media_id, :size, :part_size, :parts, :upload_url, :expires_at

    # The upload link is a permission (anyone with it can send the parts), so printing hides it.
    def inspect
      shown = to_h
      shown[:upload_url] = "[hidden]" if shown.key?(:upload_url)
      "#<#{self.class.name} #{shown.inspect}>"
    end
    alias to_s inspect
  end

  # Who you are, your settings, connected accounts, and your plan with what you've used.
  class Me < Model
    fields :user, :session, :connectable_networks, :plan, :billing,
           settings: Settings, accounts: Account
  end

  # What posting_times.set returns.
  class PostingTimesResult < Model
    fields :moved, :kept, accounts: Account
  end
end
