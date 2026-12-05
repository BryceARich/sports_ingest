# frozen_string_literal: true

module SportsIngest
  module NHL
    # One team's power plays in one game: goals scored on them, out of how many.
    #
    # Not to be confused with {GameScore#power_play}, the side on a power play right now.
    #
    # @!attribute [r] goals
    #   @return [Integer] power-play goals
    # @!attribute [r] opportunities
    #   @return [Integer] power-play opportunities
    #
    # @example
    #   SportsIngest::NHL::PowerPlay.new(goals: 1, opportunities: 3).to_s # => "1/3"
    PowerPlay = Model.define(:goals, :opportunities)

    # Reopened so methods resolve inside the class.
    class PowerPlay
      # @param goals [Integer] not negative
      # @param opportunities [Integer] not negative
      # @raise [ArgumentError] if either isn't a non-negative Integer
      def initialize(goals:, opportunities:)
        self.class.check_integer(:goals, goals, min: 0)
        self.class.check_integer(:opportunities, opportunities, min: 0)
        super
      end

      # @return [String] as the NHL shows it, +goals/opportunities+
      def to_s
        "#{goals}/#{opportunities}"
      end
    end
  end
end
