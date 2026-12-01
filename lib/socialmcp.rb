# frozen_string_literal: true

require "json"
require "net/http"
require "openssl"
require "securerandom"
require "time"
require "timeout"
require "uri"

require_relative "socialmcp/version"
require_relative "socialmcp/errors"
require_relative "socialmcp/util"
require_relative "socialmcp/model"
require_relative "socialmcp/models"
require_relative "socialmcp/resources/base"
require_relative "socialmcp/resources/networks"
require_relative "socialmcp/resources/settings"
require_relative "socialmcp/resources/accounts"
require_relative "socialmcp/resources/posting_times"
require_relative "socialmcp/resources/login_links"
require_relative "socialmcp/resources/posts"
require_relative "socialmcp/resources/uploads"
require_relative "socialmcp/resources/media"
require_relative "socialmcp/client"

# Post and schedule to X, LinkedIn and more from Ruby.
#
#   client = SocialMCP::Client.new # reads SOCIALMCP_API_KEY
#   client.posts.create(text: "Shipped dark mode today", networks: %w[x linkedin])
#
# See https://getsocialmcp.com/docs/api
module SocialMCP
end
