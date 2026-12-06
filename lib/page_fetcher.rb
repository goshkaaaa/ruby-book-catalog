# frozen_string_literal: true

require "mechanize"

module WebDataCollector
  NETWORK_ERRORS = [Mechanize::Error, Timeout::Error, SocketError, SystemCallError, IOError,
                    OpenSSL::SSL::SSLError, URI::Error,
                    (Net::HTTP::Persistent::Error if defined?(Net::HTTP::Persistent::Error))].compact.freeze

  Page = Struct.new(:url, :doc)

  class MechanizeFetcher
    DEFAULT_USER_AGENT = "WebDataCollector/1.0 (educational project)"

    def initialize(timeout: 15, user_agent: DEFAULT_USER_AGENT, respect_robots: true)
      @agent = Mechanize.new do |a|
        a.open_timeout = timeout
        a.read_timeout = timeout
        a.user_agent = user_agent
        a.robots = respect_robots
        a.max_history = 1
      end
    end

    def fetch(url)
      page = @agent.get(url)
      raise ParsingError, "#{url} did not return an HTML document (#{page.class})" unless page.is_a?(Mechanize::Page)

      Page.new(page.uri.to_s, page.parser)
    rescue Mechanize::ResponseCodeError => e
      raise NetworkError.new("HTTP #{e.response_code} while fetching #{url}", url: url)
    rescue Mechanize::RobotsDisallowedError
      raise NetworkError.new("robots.txt disallows fetching #{url}", url: url)
    rescue *NETWORK_ERRORS => e
      raise NetworkError.new("Cannot fetch #{url}: #{e.class}: #{e.message}", url: url)
    end
  end
end
