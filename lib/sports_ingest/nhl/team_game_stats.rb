# frozen_string_literal: true

module SportsIngest
  module NHL
    # One team's stats in one game so far, one side of a {GameStats}.
    #
    # Every field is +nil+ when the NHL has no stats for the game, which is the case before it
    # starts. A zero is a real zero.
    #
    # @!attribute [r] shots
    #   @return [Integer, nil] shots on goal
    # @!attribute [r] hits
    #   @return [Integer, nil]
    # @!attribute [r] blocked_shots
    #   @return [Integer, nil] the NHL's +blockedShots+
    # @!attribute [r] faceoffs_won
    #   @return [Integer, nil]
    # @!attribute [r] faceoffs_taken
    #   @return [Integer, nil] faceoffs in the game so far, the same for both sides
    # @!attribute [r] faceoff_pct
    #   @return [Float, nil] the share of faceoffs won, from +0.0+ to +1.0+, as the NHL gives it
    #     (six decimals)
    # @!attribute [r] giveaways
    #   @return [Integer, nil]
    # @!attribute [r] takeaways
    #   @return [Integer, nil]
    # @!attribute [r] penalty_minutes
    #   @return [Integer, nil]
    # @!attribute [r] power_play
    #   @return [PowerPlay, nil] goals and opportunities
    TeamGameStats = Model.define(:shots, :hits, :blocked_shots, :faceoffs_won, :faceoffs_taken, :faceoff_pct,
      :giveaways, :takeaways, :penalty_minutes, :power_play)

    # Reopened so methods resolve inside the class.
    class TeamGameStats
      # The fields that are non-negative Integers.
      COUNTS = %i[shots hits blocked_shots faceoffs_won faceoffs_taken giveaways takeaways penalty_minutes].freeze

      # @param faceoff_pct [Numeric, nil] from 0 to 1
      # @param power_play [PowerPlay, Hash, nil]
      # @param counts [Hash{Symbol => Integer, nil}] any of {COUNTS}, each not negative
      # @raise [ArgumentError] if a field is unknown, the wrong type or out of range
      def initialize(faceoff_pct: nil, power_play: nil, **counts)
        unknown = counts.keys - COUNTS
        raise ArgumentError, "unknown field #{unknown.first.inspect}" unless unknown.empty?

        COUNTS.each { |name| self.class.check_integer(name, counts[name], min: 0, allow_nil: true) }
        check_share(:faceoff_pct, faceoff_pct)

        super(
          **COUNTS.to_h { |name| [name, counts[name]] },
          faceoff_pct: faceoff_pct&.to_f, power_play: PowerPlay.coerce(power_play)
        )
      end

      # @return [Boolean] whether the NHL gave this side any stats
      def reported?
        to_h.values.any? { |value| !value.nil? }
      end

      private

      def check_share(name, value)
        return if value.nil? || (value.is_a?(Numeric) && value.between?(0, 1))

        raise ArgumentError, "#{name} must be a number from 0 to 1 or nil, got #{value.inspect}"
      end
    end
  end
end
