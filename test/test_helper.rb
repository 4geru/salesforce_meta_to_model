# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "salesforce_meta_to_model"
require "minitest/autorun"

FIXTURE_ROOT = File.expand_path("fixtures", __dir__)
PROJECT_ROOT = File.expand_path("..", __dir__)
