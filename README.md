# SocialMCP Ruby SDK

[![Gem Version](https://img.shields.io/gem/v/socialmcp.svg)](https://rubygems.org/gems/socialmcp)
[![CI](https://github.com/socialmcp/socialmcp-ruby/actions/workflows/ci.yml/badge.svg)](https://github.com/socialmcp/socialmcp-ruby/actions/workflows/ci.yml)

Post and schedule to X (Twitter), LinkedIn and more from your Ruby app. Write the post once; [SocialMCP](https://getsocialmcp.com) checks it fits every network, threads it where it can, and puts it on your calendar, where you can see and edit it before it goes out.

- No runtime dependencies: plain `net/http`, Ruby 3.0+
- Feels like Ruby: keyword arguments, snake_case everywhere, Enumerators for paging
- Safe retries: a post is never sent twice
- Large videos upload straight from disk
- RBS type signatures included

## Install

```bash
bundle add socialmcp
```

Or `gem install socialmcp`.

## Get an API key

Sign up at [getsocialmcp.com](https://getsocialmcp.com) (start free, no card needed), connect your accounts, then create a key under [Settings → Developers](https://getsocialmcp.com/app/settings?section=developers).

```bash
export SOCIALMCP_API_KEY=smcp_...
```

## Post now

```ruby
require "socialmcp"

client = SocialMCP::Client.new # reads SOCIALMCP_API_KEY

post = client.posts.create(
  text: "Shipped dark mode today 🌙",
  networks: %w[x linkedin]
)

post.targets.each { |t| puts "#{t.network}: #{t.status}" }
```

## Examples

### A thread

On X, Bluesky and Threads each part is its own post in a chain. On LinkedIn the parts are joined into one post (you can change that in Settings).

```ruby
client.posts.create(
  parts: [
    { text: "We rebuilt our editor from scratch. Here is what we learned 🧵" },
    { text: "1. Start with the undo stack, not the toolbar." },
    { text: "2. Measure typing latency on the slowest laptop you can find." }
  ]
)
```

### Schedule it

```ruby
client.posts.create(
  text: "Our Black Friday sale starts now",
  scheduled_at: Time.utc(2026, 11, 27, 9) # or an ISO 8601 string, or 2.days.from_now in Rails
)
```

### Put it in your next posting slot

Set the times you like to post once, and new posts fill the next free slot, like a queue.

```ruby
client.posting_times.set(times: [{ time: "09:00", days: %w[mon tue wed thu fri] }])

post = client.posts.create(text: "Tip of the day: …", posting_time: "next")
puts post.scheduled_at
```

### Images and videos

```ruby
image = client.media.upload("screenshot.png", alt: "The new dashboard in dark mode")
video = client.media.upload("demo.mp4", alt: "A 30-second tour") # up to 1 GB, streamed from disk

client.posts.create(parts: [{ text: "Dark mode is here", media_ids: [image.id] }])

# Or from a link (Dropbox and Google Drive share links work too):
from_link = client.media.create(url: "https://example.com/launch.mp4")
```

`media.upload` takes a path, a `Pathname`, an `IO`/`File`/`StringIO`, or a Rails upload (`params[:file]`).

### An X Article

A long-form post with a title, written in Markdown: headings, bold, lists, quotes, code blocks, tables and images. Articles go to X only, on accounts with X Premium.

```ruby
cover = client.media.upload("cover.png")

client.posts.create(
  article: { title: "How we cut our build time in half", cover: cover.id }, # cover is optional
  text: "## The problem\n\nOur CI took **22 minutes**.\n\n- Cache the dependencies\n- Split the test suite",
  networks: %w[x]
)
```

To put an uploaded image in the body, give it a line of its own: `![What it shows](#{image.id} "Caption")`. `accounts.list` says which X accounts can publish Articles (`account.x.allows_articles`).

### A different version for each network

```ruby
client.posts.create(
  text: "v2.0 is out: faster sync, offline mode and a new API.",
  overrides: {
    linkedin: [{ text: "Today we released v2.0. Three things our customers asked for most: …" }]
  }
)
```

### List posts

```ruby
# One page
page = client.posts.list(status: "scheduled", limit: 50)
page.posts.each { |post| puts post.id }
page.next_cursor # nil on the last page

# Every page, fetched only as you go (an Enumerator)
client.posts.list_all(status: %w[failed missed]).each do |post|
  client.posts.retry(post.id)
end

client.posts.list_all.first(10) # fetches just what it needs

# Catch every post that published or failed since you last checked
client.posts.list_all(updated_since: last_checked_at).each do |post|
  notify(post) if %w[published failed].include?(post.status)
  last_checked_at = post.updated_at # oldest change first, so this is where to pick up next time
end
```

### Edit, cancel, delete

```ruby
client.posts.update(post.id, text: "Fixed a typo", scheduled_at: "2026-12-01T10:00:00Z")
client.posts.cancel(post.id)
client.posts.delete(post.id, from_networks: true) # also removes it from X, LinkedIn…
```

### Accounts, networks and settings

```ruby
accounts = client.accounts.list
networks = client.networks.list # character limits, threads, images per post
me = client.me # you, your plan and what you've used this month
client.settings.update(timezone: "Europe/Berlin")

# A link that opens the dashboard to connect another account
url = client.accounts.connect(:linkedin).url
```

### Reading responses

Responses are objects with snake_case readers. Fields added to the API later work too, so an API update never breaks your code.

```ruby
post.scheduled_at        # "2026-12-01T10:00:00.000Z"
post.needs_approval?     # false
post[:scheduled_at]      # same as post.scheduled_at ("scheduledAt" works too)
post.to_h                # a plain Hash with snake_case Symbol keys
post.to_json             # the JSON as the API sent it
```

## Rails

Put the key in your credentials (`bin/rails credentials:edit`):

```yaml
socialmcp:
  api_key: smcp_...
```

Then make one client for the app in `config/initializers/socialmcp.rb`. It's safe to share between threads (Puma, Sidekiq):

```ruby
Rails.configuration.x.socialmcp = SocialMCP::Client.new(
  api_key: Rails.application.credentials.dig(:socialmcp, :api_key)
)
```

Post from a job, so a slow network never holds up a request:

```ruby
class AnnounceReleaseJob < ApplicationJob
  retry_on SocialMCP::APIConnectionError, wait: :polynomially_longer

  def perform(release)
    Rails.configuration.x.socialmcp.posts.create(
      text: "#{release.name} is out: #{release.summary}",
      posting_time: "next",
      idempotency_key: "release-#{release.id}" # the job can run again without posting twice
    )
  end
end
```

Uploads from a form go straight through: `client.media.upload(params[:video], alt: params[:alt])` uses the file's own name and type.

## Errors

Every error is a `SocialMCP::Error`. When the API says no, you get a `SocialMCP::APIError` with a stable `code` to branch on:

```ruby
begin
  client.posts.create(text: long_text, networks: %w[x])
rescue SocialMCP::RateLimitError
  # A posting limit: the daily limit, or another post on that account too close in time
rescue SocialMCP::APIError => e
  raise unless e.code == "too_long"

  puts e.message # "Too long for X (312/280)."
  p e.details    # {"network" => "x", ...}
end
```

| Status | Class |
|---|---|
| 400 | `SocialMCP::BadRequestError` |
| 401 | `SocialMCP::AuthenticationError` |
| 403 | `SocialMCP::PermissionDeniedError` |
| 404 | `SocialMCP::NotFoundError` |
| 409 | `SocialMCP::ConflictError` |
| 410 | `SocialMCP::GoneError` |
| 413 | `SocialMCP::PayloadTooLargeError` |
| 415 | `SocialMCP::UnsupportedMediaTypeError` |
| 422 | `SocialMCP::UnprocessableEntityError` |
| 429 | `SocialMCP::RateLimitError` |
| 5xx | `SocialMCP::InternalServerError` |
| no answer | `SocialMCP::APIConnectionError`, `SocialMCP::APITimeoutError` |

Each `APIError` has `status`, `code`, `message`, `details` and the response `headers`.

## Retries

Network errors, timeouts and 5xx answers are retried twice with backoff. `posts.create` sends an idempotency key, so a retry never posts twice; pass your own `idempotency_key:` to make your own retries safe too. Posting limits (429) are not retried.

## Configuration

```ruby
client = SocialMCP::Client.new(
  api_key: "smcp_...",                       # default: ENV["SOCIALMCP_API_KEY"]
  base_url: "https://getsocialmcp.com/api/v1", # default: ENV["SOCIALMCP_BASE_URL"], then this
  timeout: 60,                                # seconds
  max_retries: 2
)

# Per request
client.posts.list(limit: 10, request_options: { timeout: 5, max_retries: 0 })
```

## Development

```bash
bundle install
bundle exec rake          # tests, RuboCop and RBS
bundle exec rake rbs_test # the tests with every call checked against sig/
```

The tests run against a real local HTTP server. To also run the live tests against a SocialMCP API, set `SOCIALMCP_TEST_API_KEY` and `SOCIALMCP_TEST_BASE_URL` (they schedule posts 30 days out and delete them, so nothing is published).

## Common questions

**Do I need my own X or LinkedIn developer app?**
No. You connect your accounts in [SocialMCP](https://getsocialmcp.com) once, with each network's normal sign-in, and the SDK posts to all of them with one SocialMCP API key. No developer accounts, app reviews or tokens to refresh.

**Which networks can I post to?**
X (Twitter), LinkedIn and Bluesky today, with more on the way. The API's networks list gives each one's character limit, thread support and images per post.

**What if a post is too long for one network?**
SocialMCP checks every part against each network's limits before it accepts the post, and the error says which network and part, and by how much. A post written in parts goes out as a thread where the network has threads, and as one post where it doesn't.

**Can I see or change a post before it goes out?**
Yes. Scheduled posts appear on your SocialMCP calendar, where you can edit, reschedule or cancel them, and the SDK can do the same from your code.

**Is it free?**
You can start free, no card needed. Paid plans are on the [pricing page](https://getsocialmcp.com/pricing).

**Can an AI agent post for me instead?**
Yes. Claude, ChatGPT, Cursor and other agents connect to the same account through the [SocialMCP MCP server](https://getsocialmcp.com/docs/mcp), so posts from your agent and from your code land on one calendar.

## Also available

[Node.js](https://github.com/socialmcp/socialmcp-node) · [Python](https://github.com/socialmcp/socialmcp-python) · [Go](https://github.com/socialmcp/socialmcp-go) · [PHP](https://github.com/socialmcp/socialmcp-php) · [Java](https://github.com/socialmcp/socialmcp-java) · [.NET](https://github.com/socialmcp/socialmcp-dotnet) · [Rust](https://github.com/socialmcp/socialmcp-rust) · [CLI](https://github.com/socialmcp/socialmcp-cli) · [n8n](https://github.com/socialmcp/n8n-nodes-socialmcp) · [Make](https://github.com/socialmcp/socialmcp-make) · [MCP server for AI agents](https://getsocialmcp.com/docs/mcp)

## Links

- [SocialMCP website](https://getsocialmcp.com)
- [API reference](https://getsocialmcp.com/docs/api)
- [Changelog](CHANGELOG.md)

## License

MIT
