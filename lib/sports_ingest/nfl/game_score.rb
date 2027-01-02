# frozen_string_literal: true

require "time"

module SportsIngest
  module NFL
    # One game on the NFL scoreboard (ADR 0168): who, when, the score, and where play stands.
    #
    # +quarter+ and the clock are +nil+ before the game starts. +possession+, +down+, +distance+,
    # +yard_line+, +yards_to_endzone+, +red_zone+ and each side's timeouts exist only while the
    # game is in progress, and are +nil+ whenever ESPN doesn't give them. All are +nil+ at
    # halftime. All but the timeouts are +nil+ when no down is waiting to be played, as after a
    # score (ADR 0166).
    #
    # Values are what ESPN reports at that read. A score or clock can go backwards when ESPN
    # corrects itself (or briefly gets it wrong), so don't treat a decrease as impossible.
    #
    # @!attribute [r] id
    #   @return [String] ESPN's event ID
    # @!attribute [r] start_time
    #   @return [Time] the scheduled start, in UTC
    # @!attribute [r] phase
    #   @return [Symbol] one of {PHASES}
    # @!attribute [r] quarter
    #   @return [Integer, nil] the current (or last) quarter; +5+ and up is overtime
    # @!attribute [r] seconds_remaining
    #   @return [Integer, nil] seconds left in the quarter
    # @!attribute [r] home_team
    #   @return [GameTeam]
    # @!attribute [r] away_team
    #   @return [GameTeam]
    # @!attribute [r] possession
    #   @return [Symbol, nil] +:home+ or +:away+
    # @!attribute [r] down
    #   @return [Integer, nil] +1+ to +4+
    # @!attribute [r] distance
    #   @return [Integer, nil] yards to go
    # @!attribute [r] yard_line
    #   @return [Integer, nil] yards from the home team's goal line, +0+ to +100+
    # @!attribute [r] yards_to_endzone
    #   @return [Integer, nil] yards the side with the ball has left, from +yard_line+ and
    #     +possession+
    # @!attribute [r] red_zone
    #   @return [Boolean, nil] ESPN's red zone flag
    # @!attribute [r] codes
    #   @return [Hash{Symbol => String}] ESPN's raw status name and state, as +:status+ and +:state+
    GameScore = Model.define(:id, :start_time, :phase, :quarter, :seconds_remaining, :home_team, :away_team,
      :possession, :down, :distance, :yard_line, :yards_to_endzone, :red_zone, :codes, schema_version: 2)

    # Reopened so constants and methods resolve inside the class.
    class GameScore
      # Where a game can stand. +:unknown+ is a status the gem can't place, such as a postponement.
      PHASES = %i[pre in_progress end_of_quarter halftime overtime final unknown].freeze

      # Phases of a game that has started and isn't over.
      LIVE_PHASES = %i[in_progress end_of_quarter halftime overtime].freeze

      # The sides +possession+ can name.
      SIDES = %i[home away].freeze

      # Status names, for a game in progress, that are just play going on.
      PLAYING_STATUSES = %w[STATUS_IN_PROGRESS STATUS_OVERTIME].freeze

      # Status names already warned about.
      WARNED = Set.new

      # @param id [String, Integer] ESPN's event ID
      # @param start_time [Time, String] the start, or an ISO 8601 string
      # @param phase [Symbol, String] one of {PHASES}
      # @param home_team [GameTeam, Hash]
      # @param away_team [GameTeam, Hash]
      # @param quarter [Integer, nil] positive
      # @param seconds_remaining [Integer, nil] not negative
      # @param possession [Symbol, String, nil] +:home+ or +:away+
      # @param down [Integer, nil] 1 to 4
      # @param distance [Integer, nil] not negative
      # @param yard_line [Integer, nil] 0 to 100
      # @param yards_to_endzone [Integer, nil] 0 to 100
      # @param red_zone [Boolean, nil]
      # @param codes [Hash{Symbol, String => String}] ESPN's raw +status+ and +state+
      # @raise [ArgumentError] if a field is the wrong type or out of range
      def initialize(id:, start_time:, phase:, home_team:, away_team:, quarter: nil, seconds_remaining: nil,
        possession: nil, down: nil, distance: nil, yard_line: nil, yards_to_endzone: nil, red_zone: nil, codes: {})
        self.class.check_integer(:quarter, quarter, min: 1, allow_nil: true)
        self.class.check_integer(:seconds_remaining, seconds_remaining, min: 0, allow_nil: true)
        self.class.check_integer(:down, down, min: 1, allow_nil: true)
        self.class.check_integer(:distance, distance, min: 0, allow_nil: true)
        self.class.check_integer(:yard_line, yard_line, min: 0, allow_nil: true)
        self.class.check_integer(:yards_to_endzone, yards_to_endzone, min: 0, allow_nil: true)
        self.class.check_boolean(:red_zone, red_zone, allow_nil: true)

        super(
          id: Identity::PlayerRef.coerce_id(id), start_time: self.class.coerce_time(start_time),
          phase: self.class.coerce_symbol(:phase, phase, PHASES),
          quarter: quarter, seconds_remaining: seconds_remaining,
          home_team: GameTeam.coerce(home_team), away_team: GameTeam.coerce(away_team),
          possession: possession && self.class.coerce_symbol(:possession, possession, SIDES),
          down: down, distance: distance, yard_line: yard_line, yards_to_endzone: yards_to_endzone,
          red_zone: red_zone,
          codes: self.class.coerce_codes(codes, keys: %i[status state]) do |_, code|
            raise ArgumentError, "codes must be Strings" unless code.is_a?(String)

            code
          end
        )
      end

      # @return [Boolean] whether the game has started and isn't over
      def live?
        LIVE_PHASES.include?(phase)
      end

      # @return [Boolean] whether the game is over
      def final?
        phase == :final
      end

      # The time left in the quarter as ESPN shows it.
      #
      # @return [String, nil] +M:SS+, or +nil+ before the game starts
      def clock
        return nil if seconds_remaining.nil?

        format("%d:%02d", *seconds_remaining.divmod(60))
      end

      class << self
        # @api private
        # @param value [Time, String]
        # @return [Time] in UTC
        # @raise [ArgumentError] if it isn't a Time or a parseable String
        def coerce_time(value)
          return value.getutc if value.is_a?(Time)
          raise ArgumentError, "start_time must be a Time or String, got #{value.inspect}" unless value.is_a?(String)

          Time.parse(value).getutc
        end

        # @api private
        # @return [Symbol] +value+ as one of +allowed+
        # @raise [ArgumentError] if it isn't one
        def coerce_symbol(name, value, allowed)
          symbol = value.to_s.to_sym
          return symbol if allowed.include?(symbol)

          raise ArgumentError, "#{name} must be one of #{allowed.join(", ")}, got #{value.inspect}"
        end

        # @api private
        # Builds a score from one event of ESPN's scoreboard payload.
        #
        # @param event [Hash] ESPN's event object
        # @param league [Symbol] +:nfl+ or +:ncaaf+
        # @return [GameScore]
        # @raise [SourceChangedError] if a field is missing or the wrong type
        def parse(event, league: :nfl)
          status = event.fetch("status")
          type = status.fetch("type")
          competition = event.fetch("competitions").fetch(0)
          sides = competition.fetch("competitors").to_h { |side| [side.fetch("homeAway"), side] }
          home = sides.fetch("home")
          away = sides.fetch("away")

          phase = phase_for(type, status.fetch("period"), event.fetch("id"), league)
          live = LIVE_PHASES.include?(phase)
          started = live || phase == :final
          # At halftime ESPN reports 0 timeouts and then 3, with a placeholder down.
          situation = (live && phase != :halftime && competition["situation"]) || {}
          down = in_range(situation["down"], 1..4)
          # After a score ESPN gives down -1, or a down 1 with no downDistanceText for the kickoff
          # to come, along with a leftover spot, possession and red zone flag.
          down = nil if situation["downDistanceText"].to_s.strip.empty?
          spot = down ? situation : {}
          possession = side_with_ball(spot["possession"], home, away)
          yard_line = in_range(spot["yardLine"], 0..100)

          new(
            id: event.fetch("id"),
            start_time: event.fetch("date"),
            phase: phase,
            quarter: started ? in_range(status.fetch("period"), 1..) : nil,
            seconds_remaining: started ? Float(status.fetch("clock")).ceil : nil,
            home_team: parse_side(home, started, in_range(situation["homeTimeouts"], 0..), league),
            away_team: parse_side(away, started, in_range(situation["awayTimeouts"], 0..), league),
            possession: possession,
            down: down,
            distance: in_range(spot["distance"], 0..),
            yard_line: yard_line,
            yards_to_endzone: yards_left(yard_line, possession),
            red_zone: spot["isRedZone"],
            codes: {status: type.fetch("name"), state: type.fetch("state")}
          )
        rescue ArgumentError, IndexError, TypeError, NoMethodError => e
          id = event["id"] if event.is_a?(Hash)
          raise SourceChangedError.new("#{league.upcase} game #{id.inspect} isn't shaped as expected: #{e.message}",
            source: league)
        end

        private

        # A game ESPN lists as "in" stays live under a status name the gem doesn't know, so it
        # keeps being polled.
        def phase_for(type, period, id, league)
          name = type.fetch("name")
          case type.fetch("state")
          when "pre" then :pre
          when "post" then type.fetch("completed") ? :final : :unknown
          when "in"
            case name
            when "STATUS_HALFTIME" then :halftime
            when "STATUS_END_PERIOD" then :end_of_quarter
            else
              warn_unknown(name, id, league) unless PLAYING_STATUSES.include?(name)
              (period > 4) ? :overtime : :in_progress
            end
          else :unknown
          end
        end

        def warn_unknown(name, id, league)
          return unless WARNED.add?(name)

          Kernel.warn("sports_ingest: #{league.upcase} game #{id} has an unknown status #{name.inspect}; " \
            "it reads as in play (see GameScore#codes)")
        end

        def parse_side(side, started, timeouts, league)
          team = side.fetch("team")
          # ESPN ranks an unranked team 99.
          rank = side.dig("curatedRank", "current")
          {id: team.fetch("id"), tri_code: team.fetch("abbreviation"), name: team["shortDisplayName"],
           rank: (rank if (1..25).cover?(rank)), league: league,
           score: started ? Integer(side.fetch("score"), 10) : nil, timeouts: timeouts}
        end

        def side_with_ball(team_id, home, away)
          return nil if team_id.nil?
          raise TypeError, "possession is a #{team_id.class}" unless team_id.is_a?(String) || team_id.is_a?(Integer)

          {home: home, away: away}.find { |_, side| side.fetch("team").fetch("id") == team_id.to_s }&.first
        end

        # ESPN fills a situation that has no down or spot with values such as -1.
        def in_range(value, range)
          return nil if value.nil?
          raise TypeError, "#{value.inspect} is not an Integer" unless value.is_a?(Integer)

          value if range.cover?(value)
        end

        def yards_left(yard_line, possession)
          return nil if yard_line.nil? || possession.nil?

          (possession == :home) ? 100 - yard_line : yard_line
        end
      end
    end
  end
end
