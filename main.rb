#!/usr/bin/env ruby
# frozen_string_literal: true

#   bundle exec ruby main.rb
#   bundle exec ruby main.rb --dsl dsl/products_pipeline.rb
require_relative "lib/web_data_collector"

exit WebDataCollector::CLI.run(ARGV)
