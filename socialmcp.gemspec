# frozen_string_literal: true

require_relative "lib/socialmcp/version"

Gem::Specification.new do |spec|
  spec.name = "socialmcp"
  spec.version = SocialMCP::VERSION
  spec.authors = ["SocialMCP"]
  spec.summary = "Post and schedule to X, LinkedIn and more from Ruby."
  spec.description = "The official Ruby SDK for the SocialMCP API: write a post once, and SocialMCP checks it " \
                     "fits every network, threads it where it can, and schedules it. No runtime dependencies."
  spec.homepage = "https://getsocialmcp.com"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.0"

  spec.metadata = {
    "homepage_uri" => spec.homepage,
    "documentation_uri" => "https://getsocialmcp.com/docs/api",
    "source_code_uri" => "https://github.com/socialmcp/socialmcp-ruby",
    "changelog_uri" => "https://github.com/socialmcp/socialmcp-ruby/blob/main/CHANGELOG.md",
    "bug_tracker_uri" => "https://github.com/socialmcp/socialmcp-ruby/issues",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir["lib/**/*.rb", "sig/**/*.rbs", "sig/**/*.yaml", "README.md", "CHANGELOG.md", "LICENSE"]
  spec.require_paths = ["lib"]
end
