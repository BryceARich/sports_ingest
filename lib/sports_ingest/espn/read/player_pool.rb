# frozen_string_literal: true

require "date"

module SportsIngest
  module ESPN
    module Read
      # Every player's actual season totals from ESPN's player pool, as raw stat lines (ADR 0034).
      #
      # - **Endpoint:** +/seasons/{id}/players?view=kona_player_info+. Each player carries a +stats+
      #   array; the season total is the entry with +statSplitTypeId+ 0 and +scoringPeriodId+ 0 and a
      #   +statSourceId+ of 0 (actual) or 1 (projected). Per-week rows are skipped.
      # - **Projections:** the same rows with +statSourceId+ 1 are the projected season totals, read by
      #   {#projected_stats} (ADR 0035).
      # - **Seasons:** +seasons: [2024, 2025]+ or +last: N+ (ADR 0006), +last: 3+ by default, counted
      #   back from {#current_season}. A season is named by its start year. ESPN names a hockey season
      #   by the year it ends (2026-27 is 2027) and a football season by the year it starts.
      # - **Errors:** ESPN answers 404 for a season it doesn't keep (hockey before 2008, football
      #   before 2004); that raises {NotFound} naming the season.
      # - **Paging:** ESPN ignores the pool's +limit+ filter on this view, but answers a request with
      #   no +X-Fantasy-Filter+ with only 50 players, so an empty players filter is sent and every
      #   season is fetched whole, once, and kept on the pool instance. +limit:+ and +offset:+ slice that copy per season
      #   (ADR 0034). A new pool fetches again; the raw cache (ADR 0009) serves repeats within its TTL.
      # - **Cache:** each season is saved to the processed cache under
      #   +espn/player_stats/<game>/<ESPN season ID>/actual+ when +processed:+ is given.
      #
      # @example Page through the 2026 season, 20 players at a time
      #   pool = SportsIngest::ESPN::Read::PlayerPool.new(game: :hockey)
      #   pool.actual_stats(seasons: [2026], limit: 20, offset: 0)
      #   pool.actual_stats(seasons: [2026], limit: 20, offset: 20) # no second ESPN request
      class PlayerPool
        # The view that holds the player pool's stats.
        VIEW = "kona_player_info"

        # How many seasons +last:+ means when neither +seasons:+ nor +last:+ is given.
        DEFAULT_LAST = 3

        # Per game: how an ESPN season ID is derived from a start year, and the month a new season
        # becomes current (ADR 0034).
        RULES = {
          hockey: {id_offset: 1, rollover_month: 10},
          football: {id_offset: 0, rollover_month: Seasons::FOOTBALL_ROLLOVER_MONTH}
        }.freeze

        # ESPN's +statSourceId+ for each kind of season total (ADR 0035).
        STAT_SOURCES = {actual: 0, projected: 1}.freeze

        # The filter that makes ESPN send the whole pool: any +X-Fantasy-Filter+ does (#142).
        WHOLE_POOL = Filter.players

        # The rest of a season-total row's keys in ESPN's +stats+ array.
        SEASON_TOTAL = {"statSplitTypeId" => 0, "scoringPeriodId" => 0}.freeze

        # @return [Symbol] +:hockey+ or +:football+
        attr_reader :game

        # @param game [Symbol] +:hockey+ or +:football+
        # @param client [Client, nil] what fetches from ESPN; +nil+ means a {Client} for +game+
        # @param processed [Cache::Processed, nil] where results are saved; +nil+ skips saving
        # @param today [Date, nil] the date {#current_season} judges by; +nil+ means today
        # @raise [ArgumentError] if +game+ isn't in {RULES}
        def initialize(game:, client: nil, processed: nil, today: nil)
          @game = game.to_sym
          raise ArgumentError, "game must be one of #{RULES.keys.join(", ")}, got #{game.inspect}" unless RULES.key?(@game)

          @client = client || Client.new(game: @game)
          @processed = processed
          @today = today
          @responses = {}
          @payloads = {}
          @season_rows = {}
        end

        # Actual season totals for every player who has a line for each season. Each season is
        # fetched once per pool; +limit+ and +offset+ page through its rows in memory.
        #
        # @param seasons [Array<Integer>, nil] start years
        # @param last [Integer, nil] the N most recent seasons; +3+ when neither keyword is given
        # @param limit [Integer, nil] at most this many players per season; +nil+ returns them all
        # @param offset [Integer] skip this many players per season before +limit+ applies
        # @return [Array<PlayerStats>] by season, oldest first; then in ESPN's order
        # @raise [ArgumentError] for bad +seasons+ / +last+ (see {Seasons.resolve}), +limit+ or +offset+
        # @raise [NotFound] if ESPN keeps no data for a requested season
        # @raise [SourceChangedError] if a payload isn't shaped as expected
        # @raise [HTTPError, ParseError, AuthError] as {Client#get} does
        # @example
        #   SportsIngest::ESPN::Read::PlayerPool.new(game: :football).actual_stats(seasons: [2025], limit: 50)
        def actual_stats(seasons: nil, last: nil, limit: nil, offset: 0)
          season_stats(:actual, seasons: seasons, last: last, limit: limit, offset: offset,
            default_last: DEFAULT_LAST)
        end

        # Projected season totals (ESPN's +statSourceId+ 1) for every player who has one. Same paging
        # and fetching as {#actual_stats}, and the same model; the stat lines are ESPN's projections.
        #
        # @param seasons [Array<Integer>, nil] start years
        # @param last [Integer, nil] the N most recent seasons; +1+ (the current season) when neither
        #   keyword is given
        # @param limit [Integer, nil] at most this many players per season; +nil+ returns them all
        # @param offset [Integer] skip this many players per season before +limit+ applies
        # @return [Array<PlayerStats>] by season, oldest first; then in ESPN's order
        # @raise [ArgumentError] for bad +seasons+ / +last+ (see {Seasons.resolve}), +limit+ or +offset+
        # @raise [NotFound] if ESPN keeps no data for a requested season
        # @raise [SourceChangedError] if a payload isn't shaped as expected
        # @raise [HTTPError, ParseError, AuthError] as {Client#get} does
        # @example Projections for the current hockey season, the first 20 players
        #   SportsIngest::ESPN::Read::PlayerPool.new(game: :hockey).projected_stats(limit: 20)
        def projected_stats(seasons: nil, last: nil, limit: nil, offset: 0)
          season_stats(:projected, seasons: seasons, last: last, limit: limit, offset: offset, default_last: 1)
        end

        # The current season's start year on the pool's date. Hockey seasons start in October, football
        # in August (training camps), so the season that ended earlier still counts until then.
        #
        # @return [Integer] such as +2026+ for 2026-11-23 in hockey
        def current_season
          today = @today || Date.today
          (today.month >= RULES.fetch(game)[:rollover_month]) ? today.year : today.year - 1
        end

        # @param year [Integer] a season's start year
        # @return [Integer] ESPN's season ID for it, such as +2027+ for hockey 2026-27
        def espn_season_id(year)
          year + RULES.fetch(game)[:id_offset]
        end

        # @return [String] a summary without the client's cookies
        def inspect
          "#<#{self.class.name} game=#{game.inspect}>"
        end

        private

        def validate_page(limit, offset)
          valid_limit = limit.nil? || positive_integer?(limit)
          raise ArgumentError, "limit must be a positive Integer or nil, got #{limit.inspect}" unless valid_limit
          return if offset.is_a?(Integer) && !offset.negative?

          raise ArgumentError, "offset must be a non-negative Integer, got #{offset.inspect}"
        end

        def positive_integer?(value)
          value.is_a?(Integer) && value.positive?
        end

        def page(rows, limit, offset)
          rows = rows.drop(offset)
          limit ? rows.first(limit) : rows
        end

        def season_stats(source, seasons:, last:, limit:, offset:, default_last:)
          validate_page(limit, offset)
          years = Seasons.resolve(seasons: seasons, last: last, current: current_season, default_last: default_last)
          years.flat_map { page(season_rows(it, source), limit, offset) }
        end

        # The season's rows for one stat source, parsed on first use and kept for this pool.
        def season_rows(year, source)
          id = espn_season_id(year)
          @season_rows[[id, source]] ||= load_season(year, id, source)
        end

        # Parses the season's payload (once per season, shared by both stat sources) for +source+ and
        # saves the rows to the processed cache (if given).
        def load_season(year, id, source)
          response = (@responses[id] ||= fetch(year, id))
          payload = (@payloads[id] ||= @client.parse(response))
          rows = parse_players(payload, id, year, source)
          @processed&.write("espn/player_stats/#{game}/#{id}/#{source}", rows, source: Client::SOURCE,
            fetched_at: response.fetched_at, model: PlayerStats)
          rows
        end

        # Always the whole pool: ESPN ignores the view's limit filter, and sends only 50 players when
        # there's no filter header at all (#142), so an empty one is sent.
        def fetch(year, id)
          @client.get("seasons/#{id}/players", views: [VIEW], filter: WHOLE_POOL)
        rescue NotFound
          raise NotFound.new("ESPN has no #{game} data for the #{year} season (ESPN season #{id}); it keeps " \
            "only recent seasons, so ask for fewer", source: Client::SOURCE)
        end

        def parse_players(payload, id, year, source)
          changed!("a player pool should be a JSON array, got #{payload.class}") unless payload.is_a?(Array)

          payload.filter_map { |player| player_row(player, id, year, source) }
        end

        def player_row(player, id, year, source)
          changed!("a player should be a JSON object, got #{player.class}") unless player.is_a?(Hash)
          entries = player["stats"]
          # ESPN omits "stats" for players with no lines this season, so a missing key is no total.
          return nil if entries.nil?
          changed!("a player's \"stats\" should be an array, got #{entries.class}") unless entries.is_a?(Array)

          line = entries.find { season_total?(it, id, source) }
          return nil if line.nil? || line["stats"].to_h.empty?

          PlayerStats.new(player_id: player_id(player), full_name: player["fullName"],
            pro_team_id: player["proTeamId"], default_position_id: player["defaultPositionId"],
            eligible_slots: eligible_slots(player), game: game, season: year, injury_status: injury_status(player),
            stats: line_stats(line))
        end

        # ESPN's injury label, or +nil+ when it sends none; a value that isn't a String is a source change.
        def injury_status(player)
          status = player["injuryStatus"]
          changed!("a player's \"injuryStatus\" should be a String, got #{status.class}") unless status.nil? || status.is_a?(String)

          status
        end

        # The season's own eligibility, from the same payload as the stats; slot-ID order, no repeats.
        def eligible_slots(player)
          ids = player["eligibleSlots"] || []
          changed!("a player's \"eligibleSlots\" should be an array, got #{ids.class}") unless ids.is_a?(Array)
          unless ids.all?(Integer)
            changed!("a player's \"eligibleSlots\" should hold Integers, got #{ids.inspect[0, 100]}")
          end

          ids.uniq.sort.map { LineupSlots.name_for(game, it) }
        end

        def season_total?(entry, id, source)
          entry.is_a?(Hash) && entry["seasonId"] == id && entry["statSourceId"] == STAT_SOURCES.fetch(source) &&
            SEASON_TOTAL.all? { |key, value| entry[key] == value }
        end

        def player_id(player)
          id = player["id"]
          changed!("a player's \"id\" should be an Integer, got #{id.inspect}") unless id.is_a?(Integer)

          id
        end

        def line_stats(line)
          stats = line["stats"]
          changed!("a season total's \"stats\" should be an object, got #{stats.class}") unless stats.is_a?(Hash)

          stats
        end

        def changed!(message)
          raise SourceChangedError.new(message, source: Client::SOURCE)
        end
      end
    end
  end
end
