# frozen_string_literal: true

require "test_helper"
require "stringio"

# Runs against a real SocialMCP API when SOCIALMCP_TEST_API_KEY is set (and SOCIALMCP_TEST_BASE_URL,
# e.g. http://localhost:8787/api/v1). Schedules posts 30 days out and removes them: nothing goes live.
class LiveTest < Minitest::Test
  KEY = ENV.fetch("SOCIALMCP_TEST_API_KEY", nil)
  # A 1x1 PNG.
  PNG = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="

  def setup
    skip "set SOCIALMCP_TEST_API_KEY to run the live tests" if KEY.nil? || KEY.empty?
    @client = SocialMCP::Client.new(api_key: KEY, base_url: ENV.fetch("SOCIALMCP_TEST_BASE_URL", nil))
  end

  def test_schedules_finds_edits_cancels_and_deletes_a_post
    me = @client.me

    refute_nil me.user.id
    refute_empty @client.networks.list
    account = @client.accounts.list.first

    refute_nil account, "the test user needs a connected account"

    # Clear what an earlier, interrupted run left behind.
    @client.posts.list_all(status: "scheduled").each do |p|
      @client.posts.delete(p.id) if p.parts.first&.text.to_s.start_with?("SDK live test")
    end

    at = Time.at(((Time.now.to_i + (30 * 86_400)) / 60) * 60).utc
    created = @client.posts.create(text: "SDK live test (never published)", accounts: [account.id], scheduled_at: at)

    assert_equal "scheduled", created.status
    assert_equal "api", created.created_via
    assert_equal at, Time.iso8601(created.scheduled_at)

    # The same idempotency key returns the same post (an hour later: posts on one account need space between them).
    later = at + 3600
    key = "live-#{created.id}"
    again = @client.posts.create(text: "SDK live test 2", accounts: [account.id], scheduled_at: later,
                                 idempotency_key: key)
    repeat = @client.posts.create(text: "SDK live test 2", accounts: [account.id], scheduled_at: later,
                                  idempotency_key: key)

    assert_equal again.id, repeat.id

    begin
      # A second of slack for clocks and rounding: the API and this machine may not agree to the millisecond.
      before_edit = Time.now - 1
      edited = @client.posts.update(created.id, text: "SDK live test, edited")

      assert_equal "SDK live test, edited", edited.parts.first.text
      assert_operator Time.iso8601(edited.updated_at), :>=, before_edit

      changed = @client.posts.list_all(updated_since: before_edit).to_a

      assert_includes changed.map(&:id), created.id
      assert_equal "SDK live test, edited", changed.find { |p| p.id == created.id }.parts.first.text

      found = @client.posts.list_all(from: at - 86_400, to: at + 86_400).map(&:id)

      assert_includes found, created.id
      assert_equal "canceled", @client.posts.cancel(created.id).status
    ensure
      [created.id, again.id].each { |id| @client.posts.delete(id) }
    end
    assert_raises(SocialMCP::NotFoundError) { @client.posts.get(created.id) }
  end

  def test_uploads_an_image_directly_and_starts_an_upload_link
    png = StringIO.new(PNG.unpack1("m"))
    direct = @client.media.upload(png, filename: "dot.png", alt: "A dot")

    assert_equal "image/png", direct.mime
    assert_equal "A dot", direct.alt
    up = @client.uploads.create(size: png.size)

    assert_equal 1, up.parts
  end

  def test_sends_a_file_in_parts_through_an_upload_link
    # Labelled as a video so it takes the parts route; the API reads the bytes and sees a PNG.
    media = @client.media.upload(StringIO.new(PNG.unpack1("m")), filename: "dot.mp4", alt: "A dot")

    assert_match(/\Amed_/, media.id)
    assert_equal "A dot", media.alt
  end

  def test_reports_api_errors_as_typed_errors
    err = assert_raises(SocialMCP::NotFoundError) { @client.posts.get("pst_does_not_exist") }

    refute_equal "unknown", err.code
    bad = SocialMCP::Client.new(api_key: "smcp_wrong", base_url: ENV.fetch("SOCIALMCP_TEST_BASE_URL", nil))
    assert_raises(SocialMCP::AuthenticationError) { bad.me }
  end
end
