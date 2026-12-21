# frozen_string_literal: true

require "json"

module SportsIngest
  module NHL
    # Reads the NHL's two public hosts. No auth. Endpoints and quirks are in
    # +docs/sources/nhl.md+.
    #
    # - **Web API:** +https://api-web.nhle.com/v1/<path>+, through {#get_json}.
    # - **Stats REST API:** +https://api.nhle.com/stats/rest/en/<path>+, through {#stats_json}.
    # - **Caching:** requests go through {Cache::Raw} with the +:nhl+ TTL unless +http:+ is given.
    # - **Errors:** 404 raises {NotFound}, a body that isn't JSON {ParseError}; the rest come from
    #   {HTTP::Client#get}.
    #
    # @example
    #   nhl = SportsIngest::NHL::Client.new
    #   nhl.get_json("schedule/2026-11-23")["gameWeek"]
    #   nhl.stats_json("skater/summary", params: nhl.season_params(season_id: 20262027, game_type_code: 2, limit: 5))
    class Client
      # Base URL of the web API.
      BASE_URL = "https://api-web.nhle.com/v1"

      # Same as {BASE_URL}; the name M2-07 (rosters) uses.
      WEB_URL = BASE_URL

      # Base URL of the stats REST API (English).
      STATS_URL = "https://api.nhle.com/stats/rest/en"

      # The source recorded on errors and used for the cache TTL.
      SOURCE = :nhl

      # Sort for season tables. The stats API accepts only +playerId+ ascending (anything else is a
      # 400 +SORT+), and it keeps paging stable.
      STATS_SORT = [{property: "playerId", direction: "ASC"}].to_json.freeze

      # @param http [#get, nil] what requests go through; +nil+ means a {Cache::Raw} around an
      #   {HTTP::Client} for +:nhl+
      # @param configuration [Configuration, nil] settings to read; +nil+ means
      #   {SportsIngest.configuration} at request time
      # @param ttl [Integer, nil] seconds a raw-cache entry stays fresh; +nil+ means the +:nhl+ TTL.
      #   Ignored when +http:+ is given.
      # @raise [ConfigurationError] if +ttl+ isn't a non-negative Integer
      def initialize(http: nil, configuration: nil, ttl: nil)
        @http = http || Cache::Raw.new(client: HTTP::Client.new(source: SOURCE, configuration: configuration),
          configuration: configuration, ttl: ttl)
      end

      # Fetches a web API path and parses the JSON body.
      #
      # @param path [String] the path after +/v1/+, e.g. +"schedule/2026-11-23"+
      # @param params [Hash{#to_s => #to_s}] query parameters
      # @return [Hash, Array] the parsed JSON
      # @raise [NotFound] on 404
      # @raise [HTTPError] on any other failure, as {HTTP::Client#get} does
      # @raise [ParseError] if the body isn't JSON
      def get_json(path, params: {})
        parse(get(url_for(path), params: params))
      end

      # Same as {#get_json}.
      #
      # @param (see #get_json)
      # @return (see #get_json)
      # @raise (see #get_json)
      def web(path, params: {})
        get_json(path, params: params)
      end

      # Fetches a web API path without parsing it. Use it when you need the response's
      # +fetched_at+ or +stale+.
      #
      # @param path [String] the path after +/v1/+
      # @param params [Hash{#to_s => #to_s}] query parameters
      # @return [HTTP::Response] the response, possibly from the raw cache
      # @raise [NotFound] on 404
      # @raise [HTTPError] on any other failure, as {HTTP::Client#get} does
      def web_response(path, params: {})
        get(url_for(path), params: params)
      end

      # Fetches a stats REST API path and parses the JSON body.
      #
      # @param path [String] the path after +/stats/rest/en/+, e.g. +"skater/summary"+
      # @param params [Hash{#to_s => #to_s}] query parameters, such as +cayenneExp+, +start+, +limit+
      # @return [Hash, Array] the parsed JSON
      # @raise [NotFound] on 404
      # @raise [HTTPError] on any other failure, as {HTTP::Client#get} does
      # @raise [ParseError] if the body isn't JSON
      def stats_json(path, params: {})
        parse(get(url_for(path, base: STATS_URL), params: params))
      end

      # Query parameters for one season of a stats REST table (+skater/summary+, +skater/realtime+,
      # +goalie/summary+). The API checks the shape strictly and answers 400 +Unsupported request
      # (CODE)+ for anything else (#144): +gameTypeId+ first, then the +seasonId+ range written
      # +<=+ then +>=+, with +isAggregate+ and +isGame+ both +false+, a +sort+, +start+ and +limit+.
      #
      # @param season_id [Integer, String] the 8-digit season ID, e.g. +20252026+
      # @param game_type_code [Integer] the NHL's game type code: +2+ regular season, +3+ playoffs
      # @param start [Integer] the row to start at
      # @param limit [Integer] rows per page, at most 100
      # @return [Hash{Symbol => Object}] params for {#stats_json}
      def season_params(season_id:, game_type_code:, start: 0, limit: 100)
        {cayenneExp: "gameTypeId=#{game_type_code} and seasonId<=#{season_id} and seasonId>=#{season_id}",
         isAggregate: false, isGame: false, sort: STATS_SORT, start: start, limit: limit}
      end

      # Fetches a URL. Use it over {#get_json} when you need the response's +fetched_at+ or +stale+.
      #
      # @param url [String] the full URL
      # @param params [Hash{#to_s => #to_s}] query parameters
      # @return [HTTP::Response] the response, possibly from the raw cache
      # @raise [NotFound] on 404
      # @raise [HTTPError] on any other failure, as {HTTP::Client#get} does
      def get(url, params: {})
        @http.get(url, params: params)
      end

      # Parses a response body as JSON.
      #
      # @param response [HTTP::Response] a response from {#get}
      # @return [Hash, Array] the parsed JSON
      # @raise [ParseError] if the body isn't JSON
      def parse(response)
        JSON.parse(response.body)
      rescue JSON::ParserError => e
        raise ParseError.new("NHL sent a body that isn't JSON from #{response.url}: #{e.message[0, 100]}",
          source: SOURCE)
      end

      # @param path [String] the path after the base URL
      # @param base [String] {BASE_URL} or {STATS_URL}
      # @return [String] the full URL
      def url_for(path, base: BASE_URL)
        "#{base}/#{path.to_s.delete_prefix("/")}"
      end

      # @return [String]
      def inspect
        "#<#{self.class.name} #{BASE_URL}>"
      end
    end
  end
end
