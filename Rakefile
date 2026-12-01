# frozen_string_literal: true

require "bundler/gem_tasks"
require "rake/testtask"

Rake::TestTask.new(:test) do |t|
  t.libs << "test" << "lib"
  t.test_files = FileList["test/**/*_test.rb"]
  t.warning = true
end

desc "Run RuboCop"
task :rubocop do
  sh "bundle exec rubocop"
end

desc "Check the RBS signatures in sig/"
task :rbs do
  sh "bundle exec rbs -r json -r net-http -r pathname -r securerandom -r tempfile -r time -r uri -I sig validate"
end

# Two tests are left out: one passes a wrong type on purpose, and the checker walks the lazy
# Enumerator from list_all to check its type, which the laziness test would see.
desc "Run the tests with the RBS signatures checked at runtime"
task :rbs_test do
  ENV["RBS_TEST_TARGET"] = "SocialMCP::*"
  ENV["RBS_TEST_OPT"] = "-r json -r net-http -r pathname -r securerandom -r tempfile -r time -r uri -I sig"
  ENV["RBS_TEST_LOGLEVEL"] = "error"
  ENV["RBS_TEST_DOUBLE_SUITE"] = "minitest"
  load_tests = "Dir[\"test/**/*_test.rb\"].each { |f| require_relative f }"
  ruby "-Ilib -Itest -rrbs/test/setup -e '#{load_tests}' -- --exclude '/cannot_read|lazily/'"
end

task default: %i[test rubocop rbs]
