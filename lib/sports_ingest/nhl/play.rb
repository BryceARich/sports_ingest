# frozen_string_literal: true

module SportsIngest
  module NHL
    # One play of a game (ADR 0170): when, what, who it belongs to and the score after it.
    #
    # +team_id+, +team+ and +side+ are +nil+ for a play no team owns, such as the start of a period.
    #
    # @!attribute [r] id
    #   @return [Integer] the NHL's +eventId+, unique within a game and kept when the play is corrected
    # @!attribute [r] sequence
    #   @return [Integer] the NHL's order within the game (+sortOrder+)
    # @!attribute [r] period
    #   @return [Integer] +4+ and up is overtime or the shootout
    # @!attribute [r] period_type
    #   @return [String] +"REG"+, +"OT"+ or +"SO"+
    # @!attribute [r] time_in_period
    #   @return [String] time played in the period, such as +"04:59"+
    # @!attribute [r] clock
    #   @return [String] time left in the period, such as +"15:01"+
    # @!attribute [r] type
    #   @return [String] the NHL's play type, such as +"goal"+ or +"faceoff"+
    # @!attribute [r] team_id
    #   @return [Integer, nil] the team the NHL says the play belongs to
    # @!attribute [r] team
    #   @return [String, nil] that team's three-letter code
    # @!attribute [r] side
    #   @return [Symbol, nil] +:home+ or +:away+
    # @!attribute [r] scorer_id
    #   @return [Integer, nil] the scorer's NHL player ID, on goals and shootout goals
    # @!attribute [r] home_score
    #   @return [Integer] the score after the play; a shootout doesn't change it
    # @!attribute [r] away_score
    #   @return [Integer] the score after the play
    Play = Model.define(:id, :sequence, :period, :period_type, :time_in_period, :clock, :type,
      :team_id, :team, :side, :scorer_id, :home_score, :away_score)

    # Reopened so methods resolve inside the class.
    class Play
      # @return [Boolean] whether the play is a goal that counts: a shootout's aren't, as in {GoalEvents}
      def goal?
        type == "goal" && period_type != "SO"
      end
    end
  end
end
