# frozen_string_literal: true

require "test_helper"
require "open3"

class VersionTest < Minitest::Test
  def test_exe_prints_version
    out, status = Open3.capture2("ruby", File.join(PROJECT_ROOT, "exe/meta2model"), "--version")
    assert status.success?
    assert_equal "meta2model #{SalesforceMetaToModel::VERSION}\n", out
  end
end
