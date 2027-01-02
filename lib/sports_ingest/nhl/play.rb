# frozen_string_literal: true

module SportsIngest
  module NHL
    # One play of a game (ADR 0170): when, what, who it belongs to and the score after it.
    #
    # +team_id+, +team+ and +side+ are +nil+ for a play no team owns, such as the start of a period;
    # +team+ and +side+ also when the ID is neither of the game's teams.
    #
    # @!attribute [r] id
    #   @return [Integer] the NHL's +eventId+, unique within a game; assumed to be kept when the play is corrected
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
    # @!attribute [r] infraction
    #   @return [String, nil] what a penalty was for, as the NHL keys it, such as +"holding"+; +nil+ on any
    #     other play, a delayed penalty included
    # @!attribute [r] severity
    #   @return [String, nil] the NHL's penalty type, such as +"MIN"+, +"MAJ"+, +"BEN"+ or +"PS"+
    # @!attribute [r] penalty_minutes
    #   @return [Integer, nil] how long the penalty is; +0+ for a penalty shot
    # @!attribute [r] penalized_player_id
    #   @return [Integer, nil] who committed it, by NHL player ID; +nil+ for a bench penalty
    Play = Model.define(:id, :sequence, :period, :period_type, :time_in_period, :clock, :type,
      :team_id, :team, :side, :scorer_id, :home_score, :away_score,
      :infraction, :severity, :penalty_minutes, :penalized_player_id, schema_version: 2)

    # Reopened so methods resolve inside the class.
    class Play
      # The period types a play can have, as {#period_type} names them.
      PERIOD_TYPES = %w[REG OT SO].freeze

      # @param side [Symbol, String, nil]
      # @raise [ArgumentError] if a field is the wrong type or out of range, or a goal that counts has
      #   no side or scorer
      def initialize(id:, sequence:, period:, period_type:, time_in_period:, clock:, type:, home_score:, away_score:,
        team_id: nil, team: nil, side: nil, scorer_id: nil,
        infraction: nil, severity: nil, penalty_minutes: nil, penalized_player_id: nil)
        {id: id, sequence: sequence, home_score: home_score, away_score: away_score}.each { |name, value| check_integer(name, value, min: 0) }
        check_integer(:period, period, min: 1)
        {team_id: team_id, scorer_id: scorer_id}.each { |name, value| check_integer(name, value, min: 0) unless value.nil? }
        {penalty_minutes: penalty_minutes, penalized_player_id: penalized_player_id}.each { |name, value| check_integer(name, value, min: 0) unless value.nil? }
        {infraction: infraction, severity: severity}.each { |name, value| check_text(name, value) unless value.nil? }
        {time_in_period: time_in_period, clock: clock}.each { |name, value| check_clock(name, value) }
        raise ArgumentError, "period_type must be one of #{PERIOD_TYPES.join(", ")}, got #{period_type.inspect}" unless PERIOD_TYPES.include?(period_type)
        raise ArgumentError, "type must be a String, got #{type.inspect}" unless type.is_a?(String) && !type.empty?
        raise ArgumentError, "side must be :home, :away or nil, got #{side.inspect}" unless side.nil? || %i[home away].include?(side.to_sym)
        raise ArgumentError, "goal #{id} has no side or scorer" if type == "goal" && period_type != "SO" && !(side && scorer_id)

        super(
          id: id, sequence: sequence, period: period, period_type: period_type, time_in_period: time_in_period,
          clock: clock, type: type, team_id: team_id, team: team, side: side&.to_sym, scorer_id: scorer_id,
          home_score: home_score, away_score: away_score, infraction: infraction, severity: severity,
          penalty_minutes: penalty_minutes, penalized_player_id: penalized_player_id
        )
      end

      # @return [Boolean] whether the play is a goal that counts: a shootout's aren't, as in {GoalEvents}
      def goal?
        type == "goal" && period_type != "SO"
      end

      private

      def check_integer(name, value, min:)
        return if value.is_a?(Integer) && value >= min

        raise ArgumentError, "#{name} must be an Integer of at least #{min}, got #{value.inspect}"
      end

      def check_text(name, value)
        return if value.is_a?(String) && !value.empty?

        raise ArgumentError, "#{name} must be a String, got #{value.inspect}"
      end

      def check_clock(name, value)
        return if value.is_a?(String) && value.match?(/\A\d{1,2}:\d{2}\z/)

        raise ArgumentError, "#{name} must be MM:SS, got #{value.inspect}"
      end
    end
  end
end
