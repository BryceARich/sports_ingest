# frozen_string_literal: true

module SportsIngest
  module NFL
    # One play of a game (ADR 0169): when, where it started, the score after it, and what it did.
    #
    # +down+, +distance+ and +yards_to_endzone+ describe the snap, and are +nil+ for plays without
    # one, such as a timeout or the end of a quarter.
    #
    # @!attribute [r] id
    #   @return [String] ESPN's play ID, unique within a game and the same on every read
    # @!attribute [r] sequence
    #   @return [Integer] ESPN's order within the game
    # @!attribute [r] quarter
    #   @return [Integer] +5+ and up is overtime
    # @!attribute [r] seconds_remaining
    #   @return [Integer, nil] seconds left in the quarter
    # @!attribute [r] type_id
    #   @return [String] ESPN's play type ID, such as +"21"+ for a timeout
    # @!attribute [r] type
    #   @return [String] ESPN's play type name, such as +"Rush"+
    # @!attribute [r] text
    #   @return [String] ESPN's description; an overturned play holds both rulings
    # @!attribute [r] team_id
    #   @return [String, nil] ESPN's ID of the team the play started with
    # @!attribute [r] down
    #   @return [Integer, nil] +1+ to +4+
    # @!attribute [r] distance
    #   @return [Integer, nil] yards to go
    # @!attribute [r] yards_to_endzone
    #   @return [Integer, nil] yards +team_id+ had left at the snap
    # @!attribute [r] home_score
    #   @return [Integer] the score after the play
    # @!attribute [r] away_score
    #   @return [Integer] the score after the play. In college games either score can already hold a
    #     later one (ADR 0188)
    # @!attribute [r] marks
    #   @return [Array<Mark>] what the play did, turnover first; empty for most plays
    # @!attribute [r] flags
    #   @return [Array<Flag>] the penalty flags that stood or were announced on the play; empty for most, and
    #     for every college play, whose text isn't read
    Play = Model.define(:id, :sequence, :quarter, :seconds_remaining, :type_id, :type, :text,
      :team_id, :down, :distance, :yards_to_endzone, :home_score, :away_score, :marks, :flags,
      schema_version: 2)

    # Reopened so methods resolve inside the class.
    class Play
      # @param marks [Array<Mark, Hash>]
      # @param flags [Array<Flag, Hash>]
      def initialize(marks: [], flags: [], **fields)
        super(marks: marks.map { |mark| Mark.coerce(mark) }, flags: flags.map { |flag| Flag.coerce(flag) }, **fields)
      end

      # @return [Boolean] whether the play has a mark of this kind
      # @param kind [Symbol] one of {Mark::KINDS}
      def marked?(kind)
        marks.any? { |mark| mark.kind == kind }
      end
    end
  end
end
