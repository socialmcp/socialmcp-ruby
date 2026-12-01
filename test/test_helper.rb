# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "socialmcp"
require "minitest/autorun"
require_relative "fake_server"

module PostFixture
  def post_json(**over)
    {
      "id" => "pst_1", "status" => "scheduled", "kind" => "post", "parts" => [{ "text" => "hello" }],
      "scheduledAt" => "2030-01-01T09:00:00.000Z", "slotAt" => nil, "splitFrom" => nil, "publishedAt" => nil,
      "createdVia" => "api", "createdByAgent" => nil, "needsApproval" => false, "targets" => []
    }.merge(over.transform_keys(&:to_s))
  end
end
