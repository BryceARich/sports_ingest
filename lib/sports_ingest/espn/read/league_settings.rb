# frozen_string_literal: true

module SportsIngest
  module ESPN
    module Read
      # A league's settings, from the +mSettings+ and +mTeam+ views, as a plain Hash
      # (ADR 0033 in +docs/adr/0033-espn-league-settings-as-a-plain-hash.md+).
      #
      # Keys are Symbols; stat IDs are Integers ({StatIds}); slots are names ({LineupSlots}):
      #
      # - +:league_id+, +:season+, +:game+ (+"ffl"+ or +"fhl"+), +:name+, +:size+ (number of teams)
      # - +:scoring_type+: ESPN's value, such as +"H2H_POINTS"+ or +"H2H_CATEGORY"+
      # - +:scoring+: stat ID => points, for every scoring item (in a category league, the weight)
      # - +:scoring_by_slot+: slot => {stat ID => points} where a slot scores a stat differently.
      #   ESPN puts D/ST points-allowed and yards-allowed tiers here, with 0 in +:scoring+
      # - +:reverse_stat_ids+: stat IDs where lower is better, such as goals-against average
      # - +:roster_slots+: slot => count, for slots with a count above zero
      # - +:position_limits+: position name ({Positions}) => the most of that position a roster may
      #   hold, such as +{"G" => 4}+. Positions with no limit (ESPN sends +-1+) are left out; a 0 is
      #   kept for a known position and dropped for an ID no player has
      # - +:teams+: one Hash per team: +:id+, +:abbrev+, +:name+, +:owners+ (display names)
      # - +:draft_order+: the round-one order as team IDs, first pick first, or +nil+ when ESPN sends
      #   none or the list isn't every team exactly once. ESPN can hold an order before a draw, so
      #   read it with +:draft_order_type+
      # - +:draft_order_type+: ESPN's +orderType+, such as +"MANUAL"+ or +"DRAFT_START"+, or +nil+
      # - +:draft_time+: when the draft is set to start, as a UTC Time, or +nil+
      #
      # Member IDs (ESPN's +SWID+ values, one of which is the configured cookie) are left out.
      # Nothing is written to the processed cache; the raw cache holds the response.
      #
      # @example A football league's scoring, with names
      #   settings = SportsIngest::ESPN::Read::LeagueSettings.new(game: :football).fetch(12_345, season: 2026)
      #   settings[:scoring].to_h { |id, points| [SportsIngest::ESPN::Read::StatIds.abbrev(:football, id), points] }
      #   # => {"PY" => 0.04, "PTD" => 4.0, "INT" => -2.0, ...}
      #   settings[:scoring_by_slot]["D/ST"][89] # => 5.0
      #   settings[:roster_slots]                # => {"QB" => 1, "RB" => 2, ..., "BE" => 7, "IR" => 1}
      #   settings[:position_limits]             # => {"QB" => 4, "RB" => 8, "WR" => 8, "TE" => 3, ...}
      class LeagueSettings
        # The views each request asks for.
        VIEWS = %w[mSettings mTeam].freeze

        # @return [Client] the client requests go through
        attr_reader :client

        # @param game [Symbol, String, nil] +:hockey+ or +:football+ (or ESPN's +fhl+ / +ffl+); used
        #   to build a {Client} when +client+ isn't given
        # @param client [Client, nil] what fetches from ESPN; its game wins over +game+
        # @raise [ArgumentError] if neither is given, or +game+ is unknown
        def initialize(game: nil, client: nil)
          raise ArgumentError, "give game: or client:" if game.nil? && client.nil?

          @client = client || Client.new(game: game)
        end

        # Fetches and parses a league's settings, for the current season or any past season the
        # league played (through +leagueHistory+ when the league endpoint lacks it, ADR 0137).
        #
        # @param league_id [Integer] the ID in the league's URL (+leagueId=+)
        # @param season [Integer] ESPN's season ID: the year a football season starts, the year a
        #   hockey season ends
        # @return [Hash{Symbol => Object}] the settings, as described on the class
        # @raise [AuthError] if the league is private and the cookies are missing or rejected
        # @raise [NotFound] if there's no such league, or it didn't play +season+
        # @raise [SourceChangedError] if the payload isn't shaped as expected
        # @raise [ArgumentError, HTTPError, ParseError] as {Client#league_or_history} does
        def fetch(league_id, season:)
          parse(client.league_or_history(league_id, season: season, views: VIEWS).first)
        end

        # Maps an +mSettings+ + +mTeam+ payload to the settings Hash.
        #
        # @param payload [Hash] the parsed league JSON
        # @return [Hash{Symbol => Object}] the settings, as described on the class
        # @raise [SourceChangedError] if the payload isn't shaped as expected
        def parse(payload)
          changed!("a league should be a JSON object, got #{payload.class}") unless payload.is_a?(Hash)
          settings = object(payload, "settings", "the league")
          scoring = object(settings, "scoringSettings", "settings")
          items = array(scoring, "scoringItems", "scoringSettings")

          {
            league_id: payload["id"],
            season: payload["seasonId"],
            game: client.game,
            name: settings["name"],
            size: settings["size"],
            scoring_type: scoring["scoringType"],
            scoring: items.to_h { |item| [stat_id(item), number(item["points"], "points")] },
            scoring_by_slot: scoring_by_slot(items),
            reverse_stat_ids: items.select { |item| item["isReverseItem"] }.map { |item| stat_id(item) },
            roster_slots: roster_slots(object(settings, "rosterSettings", "settings")),
            position_limits: position_limits(settings["rosterSettings"]),
            teams: teams(payload)
          }.then { |parsed| parsed.merge(draft(settings, parsed[:teams].map { it[:id] })) }
        end

        # @return [String]
        def inspect
          "#<#{self.class.name} game=#{client.game.inspect}>"
        end

        private

        def draft(settings, team_ids)
          draft = settings["draftSettings"] || {}
          changed!("draftSettings should be an object, got #{draft.class}") unless draft.is_a?(Hash)

          order, type, millis = draft.values_at("pickOrder", "orderType", "date")
          changed!("pickOrder should be an array of team IDs") unless order.nil? || (order.is_a?(Array) && order.all?(Integer))
          changed!("orderType should be a string, got #{type.class}") unless type.nil? || type.is_a?(String)
          changed!("a draft date should be an integer, got #{millis.class}") unless millis.nil? || millis.is_a?(Integer)

          complete = order && !order.empty? && order.sort == team_ids.sort_by(&:to_i)

          {
            draft_order: (order if complete),
            draft_order_type: type,
            draft_time: (Time.at(Rational(millis, 1000)).utc if millis&.positive?)
          }
        end

        def scoring_by_slot(items)
          items.each_with_object({}) do |item, by_slot|
            overrides = item["pointsOverrides"] || {}
            changed!("pointsOverrides should be an object, got #{overrides.class}") unless overrides.is_a?(Hash)

            overrides.each do |slot_id, points|
              (by_slot[slot_name(slot_id)] ||= {})[stat_id(item)] = number(points, "pointsOverrides")
            end
          end
        end

        def roster_slots(roster)
          counts = object(roster, "lineupSlotCounts", "rosterSettings")
          counts.each_with_object({}) do |(slot_id, count), slots|
            slots[slot_name(slot_id)] = count if count.is_a?(Integer) && count.positive?
          end
        end

        # ESPN keys +positionLimits+ by position ID (not slot ID); a missing object means no limits.
        # -1 is no limit. 0 is kept for a known position (a league may ban one), and dropped for
        # IDs no player has, such as football's position 0, which ESPN's defaults send as 0.
        def position_limits(roster)
          limits = roster["positionLimits"] || {}
          changed!("positionLimits should be an object, got #{limits.class}") unless limits.is_a?(Hash)

          limits.each_with_object({}) do |(position_id, limit), named|
            next unless limit.is_a?(Integer) && !limit.negative?
            next if limit.zero? && !known_position?(position_id)

            named[position_name(position_id)] = limit
          end
        end

        def known_position?(position_id)
          Positions.for(client.game).key?(Integer(position_id, exception: false))
        end

        def position_name(position_id)
          Positions.name_for(client.game, position_id)
        rescue ArgumentError
          changed!("a position ID should be an integer, got #{position_id.inspect}")
        end

        def teams(payload)
          owners = (payload["members"] || []).to_h { |member| [member["id"], member["displayName"]] }
          array(payload, "teams", "the league").map do |team|
            changed!("a team should be an object, got #{team.class}") unless team.is_a?(Hash)

            {
              id: team["id"],
              abbrev: team["abbrev"],
              name: team_name(team),
              owners: Array(team["owners"]).filter_map { |id| owners[id] }
            }
          end
        end

        # ESPN sends +name+; older seasons split it into +location+ and +nickname+.
        def team_name(team)
          return team["name"] if team["name"].is_a?(String) && !team["name"].strip.empty?

          [team["location"], team["nickname"]].compact.join(" ").strip
        end

        def stat_id(item)
          id = item.is_a?(Hash) ? item["statId"] : nil
          changed!("a scoring item should have an Integer statId, got #{item.inspect[0, 100]}") unless id.is_a?(Integer)

          id
        end

        def slot_name(slot_id)
          LineupSlots.name_for(client.game, slot_id)
        rescue ArgumentError
          changed!("a lineup slot ID should be an integer, got #{slot_id.inspect}")
        end

        def number(value, what)
          changed!("#{what} should be a number, got #{value.inspect}") unless value.is_a?(Numeric)

          value.to_f
        end

        def object(hash, key, where)
          value = hash[key]
          changed!("#{where} has no #{key.inspect} object (keys: #{hash.keys.first(10).inspect})") unless value.is_a?(Hash)

          value
        end

        def array(hash, key, where)
          value = hash[key]
          changed!("#{where} has no #{key.inspect} array (keys: #{hash.keys.first(10).inspect})") unless value.is_a?(Array)

          value
        end

        def changed!(message)
          raise SourceChangedError.new(message, source: Client::SOURCE)
        end
      end
    end
  end
end
