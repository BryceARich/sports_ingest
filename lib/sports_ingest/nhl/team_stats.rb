# frozen_string_literal: true

module SportsIngest
  module NHL
    # One game's team stats, from the +teamGameStats+ block of +/gamecenter/{id}/right-rail+
    # (ADR 0123).
    #
    # - **Polling:** the default client keeps entries fresh for {Scoreboard::TTL} seconds. Wait
    #   between reads as {PollInterval} says for the game's {GameScore}.
    # - **Before the game:** the payload has no +teamGameStats+, so every stat reads as +nil+.
    # - **Not here:** the block has no missed shots or shot attempts, and no NHL feed has time of
    #   possession.
    #
    # Categories the gem doesn't read are ignored. A block without one it does read raises
    # {SourceChangedError}.
    #
    # @example
    #   stats = SportsIngest::NHL::TeamStats.new.fetch(2026020378)
    #   stats.home.blocked_shots # => 15
    class TeamStats
      # The NHL's category for each count {TeamGameStats} holds as it comes.
      COUNT_CATEGORIES = {
        shots: "sog", hits: "hits", blocked_shots: "blockedShots", giveaways: "giveaways",
        takeaways: "takeaways", penalty_minutes: "pim"
      }.freeze

      # The NHL's +x/y+ strings, such as +"22/45"+.
      RATIO = %r{\A(\d+)/(\d+)\z}

      # @param client [Client, nil] what the NHL is read through; +nil+ means a new {Client} that
      #   keeps entries fresh for {Scoreboard::TTL} seconds
      def initialize(client: nil)
        @client = client || Client.new(ttl: Scoreboard::TTL)
      end

      # One game's team stats so far.
      #
      # @param game_id [Integer, String] the NHL game ID, all digits
      # @return [GameStats] with every stat +nil+ before the game starts
      # @raise [ArgumentError] if +game_id+ isn't all digits
      # @raise [NotFound] if the NHL has no such game
      # @raise [SourceChangedError] if the payload isn't shaped as expected
      # @raise [HTTPError, ParseError] if the request fails
      def fetch(game_id)
        id = game_id.to_s
        raise ArgumentError, "game_id must be all digits, got #{game_id.inspect}" unless id.match?(/\A\d+\z/)

        self.class.parse(@client.get_json("gamecenter/#{id}/right-rail"), game_id: id)
      end

      # @return [String]
      def inspect
        "#<#{self.class.name}>"
      end

      class << self
        # The team stats in one right-rail payload.
        #
        # @param payload [Hash] the parsed +/gamecenter/{id}/right-rail+ JSON
        # @param game_id [String, Integer] the game it was read for; the payload doesn't say
        # @return [GameStats]
        # @raise [SourceChangedError] if the payload isn't shaped as expected
        def parse(payload, game_id:)
          # Every right rail has gameInfo; without it this is some other payload, not a pregame one.
          payload.fetch("gameInfo")
          rows = payload.fetch("teamGameStats", [])
          raise TypeError, "teamGameStats is a #{rows.class}, not an Array" unless rows.is_a?(Array)

          categories = rows.to_h { |row| [row.fetch("category"), row] }
          GameStats.new(game_id: game_id, home: side(categories, "homeValue"), away: side(categories, "awayValue"))
        rescue ArgumentError, KeyError, TypeError, NoMethodError => e
          raise SourceChangedError.new("NHL team stats for game #{game_id} aren't shaped as expected: #{e.message}",
            source: Client::SOURCE)
        end

        private

        def side(categories, key)
          return TeamGameStats.new if categories.empty?

          value = lambda do |category|
            categories.fetch(category).fetch(key) || raise(TypeError, "#{category} has no #{key}")
          end
          won, taken = ratio("faceoffWins", value.call("faceoffWins"))
          goals, opportunities = ratio("powerPlay", value.call("powerPlay"))
          TeamGameStats.new(
            **COUNT_CATEGORIES.transform_values(&value),
            faceoffs_won: won, faceoffs_taken: taken, faceoff_pct: value.call("faceoffWinningPctg"),
            power_play: PowerPlay.new(goals: goals, opportunities: opportunities)
          )
        end

        def ratio(category, text)
          match = RATIO.match(text.to_s)
          raise ArgumentError, "#{category} is #{text.inspect}, not x/y" unless match

          [match[1].to_i, match[2].to_i]
        end
      end
    end
  end
end
