# frozen_string_literal: true

module SportsIngest
  module NHL
    # Both teams' stats for one game (ADR 0123), as {NHL.team_stats} returns them.
    #
    # Before the game starts the NHL has no stats: {#reported?} is +false+ and every field of
    # {#home} and {#away} is +nil+.
    #
    # @!attribute [r] game_id
    #   @return [String] the NHL game ID, as {Game#id}
    # @!attribute [r] home
    #   @return [TeamGameStats]
    # @!attribute [r] away
    #   @return [TeamGameStats]
    #
    # @example
    #   stats = SportsIngest::NHL.team_stats(2026020378)
    #   stats.home.hits           # => 17
    #   stats.away.power_play.to_s # => "0/2"
    GameStats = Model.define(:game_id, :home, :away)

    # Reopened so methods resolve inside the class.
    class GameStats
      # @param game_id [String, Integer] the NHL game ID
      # @param home [TeamGameStats, Hash]
      # @param away [TeamGameStats, Hash]
      # @raise [ArgumentError] if a field is missing or the wrong type
      def initialize(game_id:, home:, away:)
        raise ArgumentError, "home and away are required" if home.nil? || away.nil?

        super(game_id: Identity::PlayerRef.coerce_id(game_id), home: TeamGameStats.coerce(home),
              away: TeamGameStats.coerce(away))
      end

      # @return [Boolean] whether the NHL had stats for the game
      def reported?
        home.reported? || away.reported?
      end
    end
  end
end
