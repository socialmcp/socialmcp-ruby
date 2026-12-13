# frozen_string_literal: true

require "test_helper"
require "stringio"
require "tmpdir"
require "pp"
require "tempfile"
require "yaml"

class ClientTestCase < Minitest::Test
  include PostFixture

  def setup
    @api = FakeServer.new
    @client = SocialMCP::Client.new(api_key: "smcp_test", base_url: @api.url, max_retries: 2)
  end

  def teardown
    @api.close
  end

  def seen = @api.seen
end

class ClientTest < ClientTestCase
  def test_sends_the_api_key_and_client_headers
    @api.on("GET", "/api/v1/me", { body: { user: { id: "u1" } } })
    me = @client.me

    assert_equal "u1", me.user.id
    h = seen[0].headers

    assert_equal "Bearer smcp_test", h["authorization"]
    assert_equal "application/json", h["accept"]
    assert_equal "socialmcp-ruby/#{SocialMCP::VERSION}", h["user-agent"]
    assert_equal "ruby/#{SocialMCP::VERSION}", h["x-socialmcp-client"]
  end

  def test_reads_the_key_and_base_url_from_the_environment
    with_env("SOCIALMCP_API_KEY" => "smcp_env", "SOCIALMCP_BASE_URL" => "#{@api.url}/") do
      @api.on("GET", "/api/v1/settings", { body: { timezone: "UTC" } })

      assert_equal "UTC", SocialMCP::Client.new.settings.get.timezone
      assert_equal "Bearer smcp_env", seen[0].headers["authorization"]
    end
  end

  def test_explains_a_missing_api_key
    with_env("SOCIALMCP_API_KEY" => "") do
      err = assert_raises(SocialMCP::Error) { SocialMCP::Client.new }
      assert_match(/SOCIALMCP_API_KEY.*section=developers/, err.message)
    end
  end

  def test_inspect_hides_the_key
    refute_includes @client.inspect, "smcp_test"
    refute_includes @client.posts.inspect, "smcp_test"
    refute_includes PP.pp(@client.media, +""), "smcp_test"
  end

  def test_own_headers_win_over_default_headers
    client = SocialMCP::Client.new(
      api_key: "smcp_test", base_url: @api.url,
      default_headers: { "user-agent" => "mine/1", "X-SOCIALMCP-CLIENT" => "other/1",
                         "Authorization" => "Bearer stolen", "X-Request-Source" => "billing" }
    )
    @api.on("GET", "/api/v1/me", { body: { user: { id: "u1" } } })
    client.me
    h = seen[0].headers

    assert_equal "Bearer smcp_test", h["authorization"]
    assert_equal "socialmcp-ruby/#{SocialMCP::VERSION}", h["user-agent"]
    assert_equal "ruby/#{SocialMCP::VERSION}", h["x-socialmcp-client"]
    assert_equal "billing", h["x-request-source"]
  end

  def test_the_key_never_shows_in_dumps_of_the_client_or_its_resources
    [@client, @client.posts, @client.media].each do |object|
      refute_includes YAML.dump(object), "smcp_test"
      dumped = begin
        Marshal.dump(object)
      rescue TypeError
        ""
      end

      refute_includes dumped, "smcp_test"
      refute_includes object.instance_variables.map { |v| object.instance_variable_get(v).inspect }.join, "smcp_test"
    end
  end

  def test_an_upload_link_does_not_show_when_the_upload_is_printed
    up = SocialMCP::Upload.new("id" => "upl_1", "uploadUrl" => "https://up.example/u/upl_1?sig=secret", "parts" => 1)

    [up.inspect, up.to_s, String(up), PP.pp(up, +""), [up].inspect].each do |shown|
      refute_includes shown, "secret"
      assert_includes shown, "upl_1"
    end
    assert_equal "https://up.example/u/upl_1?sig=secret", up.upload_url
  end

  def test_a_key_with_a_line_break_is_refused_without_showing_it
    err = assert_raises(SocialMCP::Error) do
      SocialMCP::Client.new(api_key: "smcp_se\ncret", base_url: @api.url).me
    end

    refute_includes err.message, "cret"
    assert_includes err.message, "line break"
    assert_empty seen
    assert_equal "Bearer smcp_padded", lambda {
      @api.on("GET", "/api/v1/me", { body: { user: { id: "u1" } } })
      SocialMCP::Client.new(api_key: " smcp_padded\n", base_url: @api.url).me
      seen[0].headers["authorization"]
    }.call
  end

  def test_explains_text_that_is_not_utf8_without_sending_it
    err = assert_raises(SocialMCP::Error) { @client.posts.create(text: "Caf\xE9".b.force_encoding(Encoding::UTF_8)) }

    assert_includes err.message, "UTF-8"
    assert_empty seen
  end

  private

  def with_env(vars)
    old = vars.keys.to_h { |k| [k, ENV.fetch(k, nil)] }
    vars.each { |k, v| ENV[k] = v }
    yield
  ensure
    old.each { |k, v| ENV[k] = v }
  end
end

class ResourcesTest < ClientTestCase
  def test_calls_every_endpoint_with_the_right_method_path_query_and_body
    @api.on("GET", "/api/v1/networks", { body: { networks: [{ id: "x", characterLimit: 280 }] } })
    @api.on("PATCH", "/api/v1/settings", { body: { timezone: "Europe/Paris" } })
    @api.on("GET", "/api/v1/accounts", { body: { accounts: [{ id: "acc_1", postingTimes: [{ time: "09:00" }] }] } })
    @api.on("PATCH", "/api/v1/accounts/acc_1", { body: { id: "acc_1" } })
    @api.on("POST", "/api/v1/accounts/connect", { body: { url: "https://c", expiresAt: "z" } })
    @api.on("PUT", "/api/v1/posting-times", { body: { accounts: [], moved: 1, kept: 0 } })
    @api.on("GET", "/api/v1/posting-times/open", { body: { open: [{ at: "a", accountIds: [] }] } })
    @api.on("GET", "/api/v1/posting-times/next", { body: { next: [{ at: "b", accountIds: ["acc_1"] }] } })
    @api.on("POST", "/api/v1/login-links", { body: { url: "https://l", expiresAt: "z" } })
    @api.on("GET", "/api/v1/posts/pst_1", { body: post_json })
    @api.on("PATCH", "/api/v1/posts/pst_1", { body: post_json })
    @api.on("DELETE", "/api/v1/posts/pst_1", { body: { deleted: true, deletedFrom: [], stillLive: [] } })
    @api.on("POST", "/api/v1/posts/pst_1/cancel", { body: post_json(status: "canceled") })
    @api.on("POST", "/api/v1/posts/pst_1/retry", { body: post_json })
    @api.on("POST", "/api/v1/media", { status: 201, body: { id: "med_1" } })
    @api.on("POST", "/api/v1/uploads", { status: 201, body: { id: "upl_1", parts: 1 } })

    networks = @client.networks.list

    assert_equal 280, networks[0].character_limit
    assert_instance_of SocialMCP::NetworkInfo, networks[0]
    assert_equal "Europe/Paris", @client.settings.update(timezone: "Europe/Paris", default_networks: nil).timezone
    accounts = @client.accounts.list

    assert_equal "09:00", accounts[0].posting_times[0].time
    assert_instance_of SocialMCP::PostingTime, accounts[0].posting_times[0]
    @client.accounts.update("acc_1", x_long_posts: "on")

    assert_equal "https://c", @client.accounts.connect(:linkedin).url
    assert_equal 1, @client.posting_times.set(times: [{ time: "09:00", days: %w[mon] }]).moved
    open = @client.posting_times.open(from: Time.utc(2030, 1, 1), to: "2030-01-08T00:00:00Z")

    assert_equal 1, open.length
    nxt = @client.posting_times.next(accounts: %w[acc_1 acc_2], units: 3)

    assert_equal ["acc_1"], nxt[0].account_ids
    @client.login_links.create(path: "/app/settings")
    @client.posts.get("pst_1")
    @client.posts.update("pst_1", text: "new", scheduled_at: Time.utc(2030, 2, 1, 10))
    @client.posts.delete("pst_1", from_networks: true)

    assert_equal "canceled", @client.posts.cancel("pst_1").status
    @client.posts.retry("pst_1")
    @client.media.create(url: "https://example.com/a.png", alt: "A cat")
    @client.uploads.create(size: 1234)

    calls = seen.map { |s| "#{s.verb} #{s.path}#{"?#{s.raw_query}" if s.raw_query}" }

    assert_equal [
      "GET /api/v1/networks",
      "PATCH /api/v1/settings",
      "GET /api/v1/accounts",
      "PATCH /api/v1/accounts/acc_1",
      "POST /api/v1/accounts/connect",
      "PUT /api/v1/posting-times",
      "GET /api/v1/posting-times/open?from=2030-01-01T00%3A00%3A00.000Z&to=2030-01-08T00%3A00%3A00Z",
      "GET /api/v1/posting-times/next?accounts=acc_1%2Cacc_2&units=3",
      "POST /api/v1/login-links",
      "GET /api/v1/posts/pst_1",
      "PATCH /api/v1/posts/pst_1",
      "DELETE /api/v1/posts/pst_1?fromNetworks=true",
      "POST /api/v1/posts/pst_1/cancel",
      "POST /api/v1/posts/pst_1/retry",
      "POST /api/v1/media",
      "POST /api/v1/uploads"
    ], calls

    bodies = seen.map(&:json)

    assert_equal({ "timezone" => "Europe/Paris", "defaultNetworks" => nil }, bodies[1])
    assert_equal({ "xLongPosts" => "on" }, bodies[3])
    assert_equal({ "network" => "linkedin" }, bodies[4])
    assert_equal({ "times" => [{ "time" => "09:00", "days" => ["mon"] }] }, bodies[5])
    assert_equal({ "path" => "/app/settings" }, bodies[8])
    assert_equal({ "text" => "new", "scheduledAt" => "2030-02-01T10:00:00.000Z" }, bodies[10])
    assert_equal({ "url" => "https://example.com/a.png", "alt" => "A cat" }, bodies[14])
    assert_equal({ "size" => 1234 }, bodies[15])
    assert_equal "0", seen[12].headers["content-length"], "a POST with no body still says so"
  end

  def test_creates_a_post_with_a_generated_idempotency_key_and_iso_dates
    @api.on("POST", "/api/v1/posts", { status: 201, body: post_json })
    post = @client.posts.create(text: "Shipped", networks: %w[x], scheduled_at: Time.utc(2030, 1, 1, 9))

    assert_instance_of SocialMCP::CreatedPost, post
    body = seen[0].json

    assert_equal "Shipped", body["text"]
    assert_equal ["x"], body["networks"]
    assert_equal "2030-01-01T09:00:00.000Z", body["scheduledAt"]
    assert_match(/\A\h{8}-\h{4}-4\h{3}-[89ab]\h{3}-\h{12}\z/, body["idempotencyKey"])
    assert_equal "application/json", seen[0].headers["content-type"]
  end

  def test_keeps_a_given_idempotency_key_written_in_camel_case
    @api.on("POST", "/api/v1/posts", { status: 201, body: post_json })
    @client.posts.create(text: "Hi", idempotencyKey: "mine")

    assert_equal({ "text" => "Hi", "idempotencyKey" => "mine" }, seen[0].json)
  end

  def test_keeps_a_given_idempotency_key_and_passes_posting_time_next
    @api.on("POST", "/api/v1/posts", { status: 201, body: post_json })
    @client.posts.create(text: "Hi", posting_time: "next", idempotency_key: "mine")

    assert_equal({ "text" => "Hi", "postingTime" => "next", "idempotencyKey" => "mine" }, seen[0].json)
  end

  def test_converts_snake_case_params_to_camel_case_and_keeps_account_ids
    @api.on("POST", "/api/v1/posts", { status: 201, body: post_json })
    @client.posts.create(
      parts: [{ text: "Look", media_ids: ["med_1"] }],
      overrides: { linkedin: [{ text: "Longer version" }] },
      tiktok: { acc_tik_1: { privacy: "SELF_ONLY", allow_comment: true, ai_generated: false, consent: true } },
      idempotency_key: "k"
    )

    assert_equal(
      {
        "parts" => [{ "text" => "Look", "mediaIds" => ["med_1"] }],
        "overrides" => { "linkedin" => [{ "text" => "Longer version" }] },
        "tiktok" => { "acc_tik_1" => { "privacy" => "SELF_ONLY", "allowComment" => true, "aiGenerated" => false,
                                       "consent" => true } },
        "idempotencyKey" => "k"
      },
      seen[0].json
    )
  end

  def test_publishes_an_x_article_the_title_and_cover_go_beside_the_markdown_text
    sent = { "text" => "# Why\n\nIt was **slow**.",
             "article" => { "title" => "How we cut our build time in half", "cover" => "med_cover" } }
    @api.on("POST", "/api/v1/posts",
            { status: 201, body: post_json(kind: "article", parts: [sent.merge("mediaIds" => ["med_cover"])]) })
    created = @client.posts.create(
      text: "# Why\n\nIt was **slow**.",
      article: { title: "How we cut our build time in half", cover: "med_cover" },
      networks: %w[x], idempotency_key: "k"
    )

    assert_equal sent.merge("networks" => ["x"], "idempotencyKey" => "k"), seen[0].json
    assert_equal "article", created.kind
    article = created.parts[0].article

    assert_instance_of SocialMCP::Article, article
    assert_equal "How we cut our build time in half", article.title
    assert_equal "med_cover", article.cover
    assert_equal ["med_cover"], created.parts[0].media_ids
    assert_equal({ title: "How we cut our build time in half", cover: "med_cover" }, created.to_h[:parts][0][:article])
  end

  def test_an_article_without_a_cover_sends_no_cover_and_no_article_is_left_out
    @api.on("POST", "/api/v1/posts", { status: 201, body: post_json })
    @client.posts.create(text: "Body", article: { title: "No cover", cover: nil }, idempotency_key: "k")
    @client.posts.create(text: "Body", article: { title: "No cover" }, idempotency_key: "k")
    @client.posts.create(text: "A plain post", article: nil, idempotency_key: "k")

    assert_equal '{"text":"Body","article":{"title":"No cover"},"idempotencyKey":"k"}', seen[0].body
    assert_equal seen[0].body, seen[1].body
    assert_equal '{"text":"A plain post","idempotencyKey":"k"}', seen[2].body
  end

  def test_edits_an_article_on_its_part_and_gives_another_network_its_own_version
    answer = post_json(
      kind: "article", parts: [{ text: "Shorter.", article: { title: "A new title" } }],
      targets: [{ id: "tgt_1", network: "x", parts: [{ text: "Shorter.", article: { title: "A new title" } }] },
                { id: "tgt_2", network: "linkedin", parts: [{ text: "We wrote it up on X." }] }]
    )
    @api.on("PATCH", "/api/v1/posts/pst_1", { body: answer })
    edited = @client.posts.update(
      "pst_1",
      parts: [{ text: "Shorter.", article: { title: "A new title" } }],
      overrides: { linkedin: [{ text: "We wrote it up on X." }] }
    )

    assert_equal(
      { "parts" => [{ "text" => "Shorter.", "article" => { "title" => "A new title" } }],
        "overrides" => { "linkedin" => [{ "text" => "We wrote it up on X." }] } },
      seen[0].json
    )
    assert_equal "A new title", edited.parts[0].article.title
    assert_nil edited.parts[0].article.cover
    assert_equal "A new title", edited.targets[0].parts[0].article.title
    assert_nil edited.targets[1].parts[0].article
  end

  def test_a_part_read_from_a_post_can_be_sent_back_with_its_article
    @api.on("GET", "/api/v1/posts/pst_1",
            { body: post_json(kind: "article", parts: [{ text: "Body", mediaIds: ["med_c"],
                                                         article: { title: "Title", cover: "med_c" } }]) })
    @api.on("POST", "/api/v1/posts", { status: 201, body: post_json })
    @client.posts.create(parts: @client.posts.get("pst_1").parts, networks: %w[x], idempotency_key: "k")

    assert_equal(
      { "parts" => [{ "text" => "Body", "mediaIds" => ["med_c"],
                      "article" => { "title" => "Title", "cover" => "med_c" } }],
        "networks" => ["x"], "idempotencyKey" => "k" },
      seen[1].json
    )
  end

  def test_networks_say_whether_they_take_articles_and_documents_and_x_accounts_whether_they_allow_articles
    @api.on("GET", "/api/v1/networks", { body: { networks: [
              { id: "x", characterLimit: 280, threads: true, maxImages: 4, documents: false, articles: true },
              { id: "linkedin", characterLimit: 3000, threads: false, maxImages: 20, documents: true, articles: false },
              { id: "old", characterLimit: 500 }
            ] } })
    @api.on("GET", "/api/v1/accounts", { body: { accounts: [
              { id: "acc_1", network: "x",
                x: { subscription: "premium", longPosts: "auto", allowsLongPosts: true, allowsArticles: true } },
              { id: "acc_2", network: "linkedin", x: nil }
            ] } })
    x, linkedin, old = @client.networks.list

    assert x.articles
    refute x.documents
    assert linkedin.documents
    refute linkedin.articles
    assert_nil old.articles, "a server that doesn't send the field yet"
    assert_nil old.documents
    on_x, on_linkedin = @client.accounts.list

    assert on_x.x.allows_articles
    assert_predicate on_x.x, :allows_articles?
    assert_nil on_linkedin.x
  end

  # Leaving accounts out means "default networks" / "every connected account": an empty list must
  # reach the API as [] (which it refuses), never be dropped.
  def test_sends_an_empty_account_list_as_is_so_it_never_means_every_account
    refusal = { status: 422, body: { error: { code: "invalid_request", message: "accounts" } } }
    @api.on("POST", "/api/v1/posts", refusal)
    @api.on("PUT", "/api/v1/posting-times", refusal)

    assert_raises(SocialMCP::UnprocessableEntityError) do
      @client.posts.create(text: "Hi", accounts: [], networks: [], idempotency_key: "k")
    end
    assert_raises(SocialMCP::UnprocessableEntityError) { @client.posting_times.set(times: [], accounts: []) }
    assert_equal({ "text" => "Hi", "accounts" => [], "networks" => [], "idempotencyKey" => "k" }, seen[0].json)
    assert_equal({ "times" => [], "accounts" => [] }, seen[1].json)
  end

  def test_responses_have_snake_case_readers_and_keep_unknown_fields
    target = { id: "tgt_1", accountId: "acc_1", network: "x", status: "published", parts: [{ text: "hello" }],
               partsPublished: 1, url: "https://x.com/1", newThing: { deepField: 1 } }
    @api.on("GET", "/api/v1/posts/pst_1", { body: post_json(targets: [target], brandNewField: "yes") })
    post = @client.posts.get("pst_1")

    assert_instance_of SocialMCP::Post, post
    assert_equal "2030-01-01T09:00:00.000Z", post.scheduled_at
    refute_predicate post, :needs_approval?
    assert_equal "yes", post.brand_new_field
    assert_equal "yes", post["brandNewField"]
    assert_equal "yes", post[:brand_new_field]
    assert_respond_to post, :brand_new_field
    t = post.targets.first

    assert_instance_of SocialMCP::Target, t
    assert_equal "acc_1", t.account_id
    assert_equal 1, t.parts_published
    assert_equal 1, t.new_thing.deep_field
    assert_equal "hello", t.parts[0].text
    assert_equal({ deep_field: 1 }, t.to_h[:new_thing])
    assert_equal "yes", post.to_h[:brand_new_field]
    assert_equal "acc_1", JSON.parse(post.to_json)["targets"][0]["accountId"]
    assert_raises(NoMethodError) { post.not_a_field }
  end

  def test_lists_one_page_with_filters_and_list_all_follows_next_cursor_lazily
    @api.on("GET", "/api/v1/posts") do |s, res|
      case s.query["cursor"]
      when nil then res.reply(200, { posts: [post_json(id: "a"), post_json(id: "b")], nextCursor: "c2" })
      when "c2" then res.reply(200, { posts: [post_json(id: "c")], nextCursor: nil })
      end
    end
    all = @client.posts.list_all(status: %w[failed missed], limit: 2)

    assert_kind_of Enumerator, all
    assert_empty seen, "nothing is fetched until you iterate"
    assert_equal %w[a], all.first(1).map(&:id)
    assert_equal 1, seen.length, "first(1) fetches one page"
    assert_equal %w[a b c], all.map(&:id)
    assert_equal %w[status=failed%2Cmissed&limit=2 status=failed%2Cmissed&limit=2&cursor=c2],
                 seen.drop(1).map(&:raw_query)

    ids = []
    @client.posts.list_all(status: "failed") { |p| ids << p.id }

    assert_equal %w[a b c], ids
    page = @client.posts.list(from: Time.utc(2030, 1, 1), limit: 1)

    assert_instance_of SocialMCP::PostPage, page
    assert_equal "c2", page.next_cursor
    assert_equal({ "from" => "2030-01-01T00:00:00.000Z", "limit" => "1" }, seen.last.query)
  end

  def test_list_all_stops_on_an_empty_next_cursor
    @api.on("GET", "/api/v1/posts", { body: { posts: [post_json(id: "a")], nextCursor: "" } })

    assert_equal %w[a], @client.posts.list_all.map(&:id)
    refute(seen.any? { |s| s.query.key?("cursor") }, "an empty cursor is the last page, not a cursor to send")
  end

  def test_lists_posts_changed_since_a_time_on_every_page
    @api.on("GET", "/api/v1/posts") do |s, res|
      case s.query["cursor"]
      when nil then res.reply(200, { posts: [post_json(id: "a", updatedAt: "2030-01-01T10:00:00.000Z")],
                                     nextCursor: "c2" })
      when "c2" then res.reply(200, { posts: [post_json(id: "b", updatedAt: "2030-01-01T11:00:00.000Z")],
                                      nextCursor: nil })
      end
    end
    since = Time.utc(2030, 1, 1, 9, 30)
    posts = @client.posts.list_all(updated_since: since, status: %w[published failed]).to_a

    assert_equal %w[a b], posts.map(&:id)
    assert_equal "2030-01-01T10:00:00.000Z", posts[0].updated_at
    assert_equal [{ "updatedSince" => "2030-01-01T09:30:00.000Z", "status" => "published,failed" },
                  { "updatedSince" => "2030-01-01T09:30:00.000Z", "status" => "published,failed", "cursor" => "c2" }],
                 seen.map(&:query).uniq

    @client.posts.list(updated_since: DateTime.new(2030, 1, 1, 9, 30, 0, "+05:00"))
    @client.posts.list(updated_since: "2030-01-01T09:30:00Z")

    assert_equal(%w[2030-01-01T04:30:00.000Z 2030-01-01T09:30:00Z], seen.last(2).map { |s| s.query["updatedSince"] })
  end
end

class ErrorsTest < ClientTestCase
  def test_turns_error_bodies_into_typed_errors_with_code_message_and_details
    @api.on("POST", "/api/v1/posts", {
              status: 422,
              body: { error: { code: "too_long", message: "Too long for X (312/280).",
                               details: { network: "x", length: 312 } } }
            })
    err = assert_raises(SocialMCP::UnprocessableEntityError) { @client.posts.create(text: "x" * 312) }

    assert_kind_of SocialMCP::APIError, err
    assert_kind_of SocialMCP::Error, err
    assert_equal 422, err.status
    assert_equal "too_long", err.code
    assert_equal "Too long for X (312/280).", err.message
    assert_equal({ "network" => "x", "length" => 312 }, err.details)
    assert_equal "application/json", err.headers["content-type"]
    assert_equal 1, seen.length
  end

  def test_maps_statuses_to_classes_and_copes_with_a_body_that_is_not_json
    {
      400 => SocialMCP::BadRequestError, 401 => SocialMCP::AuthenticationError,
      403 => SocialMCP::PermissionDeniedError, 404 => SocialMCP::NotFoundError, 409 => SocialMCP::ConflictError,
      410 => SocialMCP::GoneError, 413 => SocialMCP::PayloadTooLargeError,
      415 => SocialMCP::UnsupportedMediaTypeError, 418 => SocialMCP::APIError
    }.each do |status, klass|
      @api.on("GET", "/api/v1/me", { status: status, body: { error: { code: "c#{status}", message: "m" } } }, times: 1)
      err = assert_raises(SocialMCP::APIError) { @client.me }

      assert_instance_of klass, err
      assert_equal "c#{status}", err.code
    end

    @api.on("GET", "/api/v1/posts/nope") { |_, res| res.reply(404, "Not here", "content-type" => "text/plain") }
    err = assert_raises(SocialMCP::NotFoundError) { @client.posts.get("nope") }

    assert_equal "unknown", err.code
    assert_equal "Not here", err.message
    assert_nil err.details
  end

  def test_a_2xx_answer_that_is_not_json_is_a_base_error_and_is_not_retried
    @api.on("GET", "/api/v1/me") { |_, res| res.reply(200, "<html>Proxy login</html>", "content-type" => "text/html") }
    err = assert_raises(SocialMCP::Error) { @client.me }

    assert_instance_of SocialMCP::Error, err
    assert_includes err.message, "Proxy login"
    assert_equal 1, seen.length
  end

  def test_an_answer_missing_its_list_or_object_is_a_base_error
    @api.on("GET", "/api/v1/networks", { body: {} })
    @api.on("GET", "/api/v1/accounts", { body: { accounts: nil } })
    @api.on("GET", "/api/v1/posting-times/open", { body: [] })
    @api.on("GET", "/api/v1/posting-times/next", { body: { next: "soon" } })
    @api.on("GET", "/api/v1/posts", { body: { nextCursor: nil } })
    @api.on("GET", "/api/v1/posts/pst_1") { |_, res| res.reply(200, "") }
    @api.on("GET", "/api/v1/me", { body: [1, 2] })

    calls = {
      "networks" => -> { @client.networks.list },
      "accounts" => -> { @client.accounts.list },
      "open" => -> { @client.posting_times.open(from: "a", to: "b") },
      "next" => -> { @client.posting_times.next(accounts: %w[acc_1]) },
      "posts" => -> { @client.posts.list_all.to_a },
      "post" => -> { @client.posts.get("pst_1") },
      "me" => -> { @client.me }
    }
    calls.each do |name, call|
      err = assert_raises(SocialMCP::Error, name) { call.call }

      assert_instance_of SocialMCP::Error, err, name
    end
  end
end

class RetriesTest < ClientTestCase
  def test_retries_503_and_honours_retry_after_sending_the_same_idempotency_key
    @api.on("POST", "/api/v1/posts", { status: 503, body: { error: { code: "busy", message: "Busy" } },
                                       headers: { "retry-after" => "0" } }, times: 1)
    @api.on("POST", "/api/v1/posts", { status: 201, body: post_json })
    started = now
    @client.posts.create(text: "Hi")

    assert_operator now - started, :<, 0.4, "Retry-After: 0 means no backoff"
    assert_equal 2, seen.length
    assert_equal seen[0].json["idempotencyKey"], seen[1].json["idempotencyKey"]
  end

  def test_waits_as_long_as_retry_after_says
    @api.on("GET", "/api/v1/me", { status: 503, headers: { "retry-after" => "1" } }, times: 1)
    @api.on("GET", "/api/v1/me", { body: { user: { id: "u1" } } })
    started = now
    @client.me

    assert_operator now - started, :>=, 0.95
  end

  def test_gives_up_after_max_retries_with_the_last_error
    @api.on("GET", "/api/v1/me", { status: 500, body: { error: { code: "internal", message: "Oops" } },
                                   headers: { "retry-after" => "0" } })
    assert_raises(SocialMCP::InternalServerError) { @client.me }
    assert_equal 3, seen.length
  end

  def test_never_retries_429_or_422
    @api.on("POST", "/api/v1/posts", { status: 429, body: { error: { code: "daily_limit", message: "Limit" } },
                                       headers: { "retry-after" => "0" } })
    assert_raises(SocialMCP::RateLimitError) { @client.posts.create(text: "Hi") }
    assert_equal 1, seen.length

    @api.on("GET", "/api/v1/me", { status: 422, body: { error: { code: "invalid", message: "No" } } })
    assert_raises(SocialMCP::UnprocessableEntityError) { @client.me }
    assert_equal 2, seen.length
  end

  def test_retries_a_dropped_connection_then_reports_it
    @api.on("GET", "/api/v1/me") { |_, res| res.destroy }
    err = assert_raises(SocialMCP::APIConnectionError) { @client.me(request_options: { max_retries: 1 }) }

    refute_kind_of SocialMCP::APITimeoutError, err
    assert_equal 2, seen.length
  end

  def test_times_out
    @api.on("GET", "/api/v1/me") { |_, res| res.hang }
    assert_raises(SocialMCP::APITimeoutError) { @client.me(request_options: { timeout: 0.2, max_retries: 0 }) }
  end

  def test_reports_a_tls_failure_as_a_connection_error_and_retries_it
    server = TCPServer.new("127.0.0.1", 0)
    tries = 0
    thread = Thread.new do
      loop do
        socket = server.accept
        tries += 1
        socket.readpartial(4096)
        socket.write("HTTP/1.1 400 Bad Request\r\ncontent-length: 0\r\n\r\n")
        socket.close
      end
    rescue IOError, SystemCallError
      nil
    end
    client = SocialMCP::Client.new(api_key: "k", base_url: "https://127.0.0.1:#{server.addr[1]}/api/v1", max_retries: 1)
    err = assert_raises(SocialMCP::APIConnectionError) { client.me }

    assert_includes err.message, "SSL"
    assert_equal 2, tries
  ensure
    thread&.kill
    server&.close
  end

  def test_reports_a_server_that_is_not_there
    port = TCPServer.open("127.0.0.1", 0) { |s| s.addr[1] }
    client = SocialMCP::Client.new(api_key: "k", base_url: "http://127.0.0.1:#{port}/api/v1", max_retries: 0)
    assert_raises(SocialMCP::APIConnectionError) { client.me }
  end

  def test_a_retry_after_that_is_not_a_finite_number_falls_back_to_backoff
    %w[Infinity 1e400].each do |value|
      @api.on("GET", "/api/v1/me", { status: 503, headers: { "retry-after" => value } }, times: 1)
    end
    @api.on("GET", "/api/v1/me", { body: { user: { id: "u1" } } })
    started = now

    assert_equal "u1", @client.me.user.id
    assert_equal 3, seen.length
    # Backoff is 0.5 s then 1 s (each up to 25% less), never 60 s a try.
    assert_operator now - started, :>=, 1.1
    assert_operator now - started, :<, 5
  end

  def test_the_timeout_covers_reading_the_body
    body = JSON.generate({ user: { id: "u1" } })
    @api.on("GET", "/api/v1/me") do |_, res|
      res.socket.write("HTTP/1.1 200 OK\r\ncontent-type: application/json\r\n" \
                       "content-length: #{body.bytesize}\r\nconnection: close\r\n\r\n")
      body.each_char do |c|
        res.socket.write(c)
        sleep 0.1
      end
      res.destroy
    end
    started = now

    assert_raises(SocialMCP::APITimeoutError) { @client.me(request_options: { timeout: 0.5, max_retries: 0 }) }
    assert_operator now - started, :<, 1.2, "a body sent a byte at a time still ends at the timeout"
  end

  private

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end

class MediaUploadTest < ClientTestCase
  def test_sends_an_image_from_a_path_as_multipart_with_alt_text
    @api.on("POST", "/api/v1/media", { status: 201, body: { id: "med_img", mime: "image/png", size: 4, alt: "Logo" } })
    Dir.mktmpdir do |dir|
      file = File.join(dir, "logo.png")
      File.binwrite(file, "\x89PNG".b)
      media = @client.media.upload(file, alt: "Logo")

      assert_instance_of SocialMCP::Media, media
      assert_equal "med_img", media.id
    end
    s = seen[0]

    assert_match(%r{\Amultipart/form-data; boundary=}, s.headers["content-type"])
    assert_equal "Bearer smcp_test", s.headers["authorization"]
    assert_includes s.body, 'name="file"; filename="logo.png"'
    assert_includes s.body, "Content-Type: image/png"
    assert_includes s.body, "\r\n\r\n\x89PNG\r\n".b
    assert_includes s.body, %(name="alt"\r\n\r\nLogo\r\n)
  end

  def test_sends_a_video_in_parts_to_the_upload_link_without_the_api_key_then_completes
    size = 25
    @api.on("POST", "/api/v1/uploads") do |_, res|
      res.reply(201, { id: "upl_1", mediaId: "med_vid", size: size, partSize: 10, parts: 3,
                       uploadUrl: "#{@api.origin}/u/upl_1", expiresAt: "z" })
    end
    failed_once = false
    @api.on("PUT", %r{\A/u/upl_1/parts/\d\z}) do |s, res|
      if s.path.end_with?("/2") && !failed_once
        failed_once = true
        next res.reply(503, { error: { code: "busy", message: "Busy" } }, "retry-after" => "0")
      end
      res.reply(200, { ok: true })
    end
    @api.on("POST", "/u/upl_1/complete", { body: { id: "med_vid", mime: "video/mp4", size: size, alt: "Demo" } })

    bytes = (0...size).map(&:chr).join.b
    media = Dir.mktmpdir do |dir|
      path = File.join(dir, "demo.mp4")
      File.binwrite(path, bytes)
      @client.media.upload(path, alt: "Demo")
    end

    assert_equal "med_vid", media.id
    assert_equal({ "size" => size, "alt" => "Demo" }, seen[0].json)
    assert_equal "Bearer smcp_test", seen[0].headers["authorization"]
    parts = seen.select { |s| s.verb == "PUT" }

    assert_equal %w[/u/upl_1/parts/1 /u/upl_1/parts/2 /u/upl_1/parts/2 /u/upl_1/parts/3], parts.map(&:path)
    parts.each do |p|
      assert_nil p.headers["authorization"]
      assert_nil p.headers["x-socialmcp-client"]
      assert_equal "application/octet-stream", p.headers["content-type"]
    end
    assert_equal [bytes[0, 10], bytes[10, 10], bytes[10, 10], bytes[20, 5]], parts.map(&:body)
    complete = seen.last

    assert_equal "/u/upl_1/complete", complete.path
    assert_nil complete.headers["authorization"]
  end

  def test_uploads_from_an_io_using_its_name_and_type_like_a_rails_upload
    upload = Struct.new(:io, :original_filename, :content_type) do
      def read(*args) = io.read(*args)
      def to_io = io
    end
    @api.on("POST", "/api/v1/uploads") do |s, res|
      res.reply(201, { id: "upl_3", mediaId: "med_3", size: s.json["size"], partSize: 4, parts: 2,
                       uploadUrl: "#{@api.origin}/u/upl_3", expiresAt: "z" })
    end
    @api.on("PUT", %r{\A/u/upl_3/parts/\d\z}, { body: {} })
    @api.on("POST", "/u/upl_3/complete", { body: { id: "med_3", mime: "video/quicktime" } })

    media = @client.media.upload(upload.new(StringIO.new("abcdefg"), "clip.bin", "video/quicktime"))

    assert_equal "med_3", media.id
    assert_equal %w[abcd efg], seen.select { |s| s.verb == "PUT" }.map(&:body)
  end

  # Browsers often label a .mov or .mp4 application/octet-stream: the file name decides then.
  def test_sends_a_small_video_with_a_generic_content_type_through_the_upload_link
    upload = Struct.new(:io, :original_filename, :content_type) do
      def read(*args) = io.read(*args)
      def to_io = io
    end
    @api.on("POST", "/api/v1/uploads") do |s, res|
      res.reply(201, { id: "upl_5", mediaId: "med_5", size: s.json["size"], partSize: 100, parts: 1,
                       uploadUrl: "#{@api.origin}/u/upl_5", expiresAt: "z" })
    end
    @api.on("PUT", "/u/upl_5/parts/1", { body: {} })
    @api.on("POST", "/u/upl_5/complete", { body: { id: "med_5", mime: "video/quicktime" } })

    from_browser = upload.new(StringIO.new("moov"), "Holiday clip.MOV", "application/octet-stream")

    assert_equal "med_5", @client.media.upload(from_browser).id
    assert_equal "med_5", @client.media.upload(StringIO.new("moov"), filename: "a.mp4", content_type: "").id
    calls = seen.map { |r| "#{r.verb} #{r.path}" }

    assert_equal ["POST /api/v1/uploads", "PUT /u/upl_5/parts/1", "POST /u/upl_5/complete"] * 2, calls
  end

  def test_keeps_a_specific_content_type_it_is_given
    @api.on("POST", "/api/v1/media", { status: 201, body: { id: "med_6" } })
    @client.media.upload(StringIO.new("GIF8".b), filename: "anim.bin", content_type: "image/gif")

    assert_includes seen[0].body, "Content-Type: image/gif"
  end

  def test_sends_an_image_over_5_mb_through_the_upload_link
    @api.on("POST", "/api/v1/uploads") do |s, res|
      res.reply(201, { id: "upl_2", mediaId: "med_big", size: s.json["size"], partSize: 8 * 1024 * 1024, parts: 1,
                       uploadUrl: "#{@api.origin}/u/upl_2", expiresAt: "z" })
    end
    @api.on("PUT", "/u/upl_2/parts/1", { body: {} })
    @api.on("POST", "/u/upl_2/complete", { body: { id: "med_big", mime: "image/png", size: 1, alt: nil } })
    big = StringIO.new("\0".b * ((5 * 1024 * 1024) + 1))

    assert_equal "med_big", @client.media.upload(big, filename: "big.png").id
    assert_equal (5 * 1024 * 1024) + 1, seen.find { |s| s.verb == "PUT" }.body.bytesize
  end

  def test_sends_an_image_whose_file_name_is_not_ascii
    @api.on("POST", "/api/v1/media", { status: 201, body: { id: "med_u" } })
    name = "Screenshot 2026-12-01 at 9.00.00\u202FAM caf\u00E9 \u{1F319}.png"
    media = @client.media.upload(StringIO.new("\x89PNG".b), filename: name, alt: "Caf\u00E9 \u{1F319}")

    assert_equal "med_u", media.id
    assert_includes seen[0].body, %(filename="#{name}").b
    assert_includes seen[0].body, "\r\n\r\n\x89PNG\r\n".b
  end

  def test_deletes_its_copy_of_a_stream_it_could_not_rewind
    @api.on("POST", "/api/v1/media", { status: 201, body: { id: "med_p" } })
    reader, writer = IO.pipe
    writer.write("\x89PNG".b)
    writer.close
    old_tmpdir = ENV.fetch("TMPDIR", nil)
    Dir.mktmpdir do |dir|
      ENV["TMPDIR"] = dir
      @client.media.upload(reader, filename: "logo.png")

      assert_empty Dir.children(dir), "the temporary copy is deleted right away, not left for GC"
    ensure
      ENV["TMPDIR"] = old_tmpdir
    end
  ensure
    reader&.close
  end

  def test_refuses_an_empty_file_before_any_request
    err = assert_raises(SocialMCP::Error) { @client.media.upload(StringIO.new(""), filename: "blank.png") }

    assert_includes err.message, "empty"
    Dir.mktmpdir do |dir|
      path = File.join(dir, "blank.mp4")
      File.binwrite(path, "")
      assert_raises(SocialMCP::Error) { @client.media.upload(path) }
    end
    assert_empty seen
  end

  def test_refuses_an_upload_link_that_does_not_fit_the_file
    links = [
      { size: 99, partSize: 10, parts: 1 },  # for another file
      { size: 25, partSize: 10, parts: 2 },  # parts don't cover the file
      { size: 25, partSize: 0, parts: 3 },   # no part size
      { size: 25, partSize: 10, parts: "3" } # not a number
    ]
    links.each do |link|
      @api.on("POST", "/api/v1/uploads", { status: 201, body: link.merge(id: "upl_x", mediaId: "med_x",
                                                                         uploadUrl: "#{@api.origin}/u/upl_x") },
              times: 1)
      err = assert_raises(SocialMCP::Error, link.inspect) do
        @client.media.upload(StringIO.new("x" * 25), filename: "clip.mp4")
      end

      assert_instance_of SocialMCP::Error, err
      assert_includes err.message, "doesn't fit"
    end
    assert_equal ["POST /api/v1/uploads"] * 4, seen.map { |r| "#{r.verb} #{r.path}" }, "no part is sent"
  end

  def test_video_parts_get_ten_minutes_unless_the_upload_has_its_own_timeout
    client = SocialMCP::Client.new(api_key: "smcp_test", base_url: @api.url, timeout: 0.3, max_retries: 0)
    @api.on("POST", "/api/v1/uploads") do |_, res|
      res.reply(201, { id: "upl_7", mediaId: "med_7", size: 4, partSize: 4, parts: 1,
                       uploadUrl: "#{@api.origin}/u/upl_7", expiresAt: "z" })
    end
    @api.on("PUT", "/u/upl_7/parts/1") do |_, res|
      sleep 0.6 # a slow uplink: longer than the client's timeout
      res.reply(200, {})
    end
    @api.on("POST", "/u/upl_7/complete", { body: { id: "med_7" } })

    assert_equal "med_7", client.media.upload(StringIO.new("moov"), filename: "a.mp4").id
    assert_raises(SocialMCP::APITimeoutError) do
      client.media.upload(StringIO.new("moov"), filename: "a.mp4", request_options: { timeout: 0.3 })
    end
  end

  def test_rejects_something_it_cannot_read
    assert_raises(ArgumentError) { @client.media.upload(42) }
  end
end
