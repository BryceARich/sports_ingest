# frozen_string_literal: true

require "json"

module SportsIngest
  module NFL
    # Reads ESPN's public NFL site API. No auth: it never sends the ESPN Fantasy +espn_s2+ or
    # +SWID+ cookies, configured or not (ADR 0168). Endpoints and quirks are in
    # +docs/sources/nfl.md+.
    #
    # Requests go through {Cache::Raw} with the +:nfl+ TTL unless +http:+ is given.
    class Client
      # Base URL of the site API.
      BASE_URL = "https://site.api.espn.com/apis/site/v2/sports/football/nfl"

      # The source recorded on errors and used for the cache TTL.
      SOURCE = :nfl

      # @param http [#get, nil] what requests go through; +nil+ means a {Cache::Raw} around an
      #   {HTTP::Client} for +:nfl+
      # @param configuration [Configuration, nil] settings to read; +nil+ means
      #   {SportsIngest.configuration} at request time
      # @param ttl [Integer, nil] seconds a raw-cache entry stays fresh; +nil+ means the +:nfl+ TTL.
      #   Ignored when +http:+ is given.
      # @raise [ConfigurationError] if +ttl+ isn't a non-negative Integer
      def initialize(http: nil, configuration: nil, ttl: nil)
        @http = http || Cache::Raw.new(client: HTTP::Client.new(source: self.class::SOURCE, configuration: configuration),
          configuration: configuration, ttl: ttl)
      end

      # Fetches a path and parses the JSON body.
      #
      # @param path [String] the path after {BASE_URL}, such as +"scoreboard"+
      # @return [Hash, Array] the parsed JSON
      # @raise [NotFound] on 404
      # @raise [HTTPError] on any other failure, as {HTTP::Client#get} does
      # @raise [ParseError] if the body isn't JSON
      def get_json(path)
        response = @http.get("#{self.class::BASE_URL}/#{path.to_s.delete_prefix("/")}")
        JSON.parse(response.body)
      rescue JSON::ParserError => e
        raise ParseError.new("ESPN sent a body that isn't JSON from #{response.url}: #{e.message[0, 100]}",
          source: self.class::SOURCE)
      end

      # @return [String]
      def inspect
        "#<#{self.class.name} #{self.class::BASE_URL}>"
      end
    end
  end
end
