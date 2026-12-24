# frozen_string_literal: true

module SportsIngest
  module NFL
    # How often to re-read a game, from its phase (as {NHL::PollInterval}, ADR 0025). It
    # recommends a wait; it doesn't sleep or fetch.
    module PollInterval
      # Seconds to wait, by {GameScore#phase}. +nil+ means stop polling.
      SECONDS = {
        pre: 60,
        in_progress: 10,
        overtime: 10,
        end_of_quarter: 30,
        halftime: 30,
        final: nil,
        unknown: 60
      }.freeze

      # @param score [GameScore] a game from {NFL.scores}
      # @return [Integer, nil] seconds to wait before the next read, or +nil+ once the game is final
      # @raise [ArgumentError] if +score+ isn't a {GameScore}
      # @example
      #   SportsIngest::NFL::PollInterval.for(score) # => 10
      def self.for(score)
        raise ArgumentError, "expected a GameScore, got #{score.class}" unless score.is_a?(GameScore)

        for_phase(score.phase)
      end

      # @param phase [Symbol] one of {GameScore::PHASES}
      # @return [Integer, nil] seconds to wait, or +nil+ for +:final+
      # @raise [ArgumentError] if +phase+ isn't one of {GameScore::PHASES}
      # @example
      #   SportsIngest::NFL::PollInterval.for_phase(:halftime) # => 30
      def self.for_phase(phase)
        raise ArgumentError, "unknown phase #{phase.inspect}" unless SECONDS.key?(phase)

        SECONDS.fetch(phase)
      end
    end
  end
end
