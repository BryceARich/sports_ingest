# frozen_string_literal: true

require "json"
require "uri"

module SportsIngest
  module ESPN
    module Read
      # Lists the ESPN Fantasy leagues the configured account is in, for one game and season
      # (ADR 0134 in +docs/adr/0134-espn-user-leagues-from-the-fan-api.md+).
      #
      # - **Source:** +GET https://fan.api.espn.com/apis/v2/fans/{SWID}?featureFlags=fantasy+. The SWID
      #   (+SPORTS_INGEST_ESPN_SWID+) is the account's secret and sits in the path, so it's percent-encoded
      #   there and redacted from every error this class raises (see {#fetch}).
      # - **Rows:** each fantasy league (+preferences[]+ entries with +type.id+ 9) in the season, with
      #   +gameId+ for the game. A challenge entry isn't a league and is skipped.
      # - **Size:** the fan payload has no team count, so each league's settings are fetched once
      #   through {LeagueSettings}. Those requests use the cookies as usual.
      #
      # @example The football leagues for 2026
      #   SportsIngest::ESPN::Read::Leagues.new(game: :football).fetch(season: 2026)
      #   # => [{league_id: 12_345, name: "...", size: 12}, ...]
      class Leagues
        # The host the account's leagues come from.
        HOST = "fan.api.espn.com"

        # Everything before the SWID.
        BASE_URL = "https://#{HOST}/apis/v2/fans"

        # The fan payload's +type.id+ for a fantasy league (a challenge entry has another).
        FANTASY_LEAGUE_TYPE_ID = 9

        # ESPN's +gameId+ for each game. Inferred, not documented: on 2026-12-19 a football league
        # open in the browser had gameId 1, and the account's NFL and NHL counts split 2/2 across
        # gameIds 1 and 4 (issue #134). Confirm against an ESPN document if one turns up.
        GAME_IDS = {football: 1, hockey: 4}.freeze

        # The source recorded on errors and used for the cache TTL.
        SOURCE = :espn

        # @return [Symbol] the game, +:football+ or +:hockey+
        attr_reader :game

        # @param game [Symbol, String] +:football+ or +:hockey+
        # @param http [#get, nil] what requests go through; +nil+ means a {Cache::Raw} around an
        #   {HTTP::Client} for +:espn+
        # @param configuration [Configuration, nil] settings to read the SWID and cookies from; +nil+
        #   means {SportsIngest.configuration} at request time
        # @raise [ArgumentError] if +game+ isn't one of {GAME_IDS}
        def initialize(game:, http: nil, configuration: nil)
          @game = game.to_s.downcase.to_sym
          raise ArgumentError, "game must be one of #{GAME_IDS.keys.join(", ")}, got #{game.inspect}" unless GAME_IDS.key?(@game)

          @configuration = configuration
          @http = http || Cache::Raw.new(client: HTTP::Client.new(source: SOURCE, configuration: configuration),
            configuration: configuration)
          @league_settings = LeagueSettings.new(client: Client.new(game: @game, http: @http, configuration: configuration))
        end

        # Lists the account's leagues for one season.
        #
        # @param season [Integer] ESPN's season ID, as in {Client#season}: the year a hockey season
        #   ends, the year a football season starts
        # @return [Array<Hash{Symbol => Object}>] one Hash per league: +:league_id+ (Integer), +:name+
        #   (String) and +:size+ (Integer, the number of teams); empty if the account has none
        # @raise [ArgumentError] if +season+ isn't a positive Integer
        # @raise [AuthError] if the SWID isn't configured, or ESPN rejects it
        # @raise [SourceChangedError] if the payload isn't shaped as expected
        # @raise [HTTPError, ParseError] on other failures; none of them carries the SWID
        # @example
        #   SportsIngest::ESPN::Read::Leagues.new(game: :hockey).fetch(season: 2027)
        def fetch(season:)
          season = positive_integer(season, "season")
          leagues(season).map do |league_id, name|
            {league_id: league_id, name: name, size: @league_settings.fetch(league_id, season: season)[:size]}
          end
        rescue SportsIngest::Error => e
          raise redacted(e), cause: nil
        end

        # @return [String] a summary that never includes the SWID
        def inspect
          "#<#{self.class.name} game=#{game.inspect}>"
        end

        private

        def leagues(season)
          preferences = payload.fetch("preferences") { changed!("the fan payload has no preferences array") }
          changed!("preferences should be an array, got #{preferences.class}") unless preferences.is_a?(Array)

          preferences.filter_map do |preference|
            entry = fantasy_league_entry(preference, season)
            next unless entry

            group = Array(entry["groups"]).first
            changed!("a league entry has no groups") unless group.is_a?(Hash) && group["groupId"].is_a?(Integer)

            [group["groupId"], entry["name"].to_s]
          end
        end

        def fantasy_league_entry(preference, season)
          return nil unless preference.is_a?(Hash) && preference.dig("type", "id") == FANTASY_LEAGUE_TYPE_ID

          entry = preference.dig("metaData", "entry")
          return nil unless entry.is_a?(Hash)
          return nil unless entry["gameId"] == GAME_IDS.fetch(game) && entry["seasonId"] == season

          entry
        end

        def payload
          @payload ||= begin
            response = @http.get("#{BASE_URL}/#{encoded_swid}", params: {"featureFlags" => "fantasy"})
            parsed = JSON.parse(response.body)
            changed!("the fan payload should be a JSON object, got #{parsed.class}") unless parsed.is_a?(Hash)
            parsed
          rescue JSON::ParserError => e
            raise ParseError.new(redact("ESPN's fan API sent a body that isn't JSON: #{e.message[0, 100]}"),
              source: SOURCE)
          end
        end

        def encoded_swid
          URI.encode_www_form_component(swid.reveal)
        end

        def swid
          value = configuration.espn_swid
          return value unless value.nil?

          raise AuthError.new("the account's leagues need the SWID cookie; set SPORTS_INGEST_ESPN_SWID or " \
            "SportsIngest.configure", source: SOURCE)
        end

        # Rebuilds an error without the SWID in its message or URL. Assigning the cause to nil keeps the
        # original, unredacted exception off the chain.
        def redacted(error)
          message = redact(error.message)
          return error.class.new(message, source: error.source) unless error.is_a?(HTTPError)

          HTTPError.new(message, status: error.status, url: error.url && redact(error.url), source: error.source)
        end

        def redact(text)
          raw = configuration.espn_swid&.reveal
          return text if raw.nil? || !text.is_a?(String)

          text.gsub(raw, "<SWID>").gsub(URI.encode_www_form_component(raw), "<SWID>")
        end

        def changed!(message)
          raise SourceChangedError.new(message, source: SOURCE)
        end

        def configuration
          @configuration || SportsIngest.configuration
        end

        def positive_integer(value, name)
          return value if value.is_a?(Integer) && value.positive?

          raise ArgumentError, "#{name} must be a positive Integer, got #{value.inspect}"
        end
      end
    end
  end
end
