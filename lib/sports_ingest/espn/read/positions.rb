# frozen_string_literal: true

module SportsIngest
  module ESPN
    module Read
      # ESPN Fantasy position IDs, per sport: a player's +defaultPositionId+ and the keys of a league's
      # +positionLimits+. These differ from {LineupSlots} (football QB is position 1 but slot 0).
      # Positions not listed here get a +"position_<id>"+ name (+docs/sources/espn.md+).
      #
      # @example
      #   SportsIngest::ESPN::Read::Positions.name_for(:football, 16) # => "D/ST"
      #   SportsIngest::ESPN::Read::Positions.name_for(:hockey, 5)    # => "G"
      module Positions
        # Football (+ffl+) positions.
        FOOTBALL = {
          1 => "QB", 2 => "RB", 3 => "WR", 4 => "TE", 5 => "K", 7 => "P", 9 => "DT", 10 => "DE", 11 => "LB",
          12 => "CB", 13 => "S", 14 => "HC", 15 => "TQB", 16 => "D/ST"
        }.freeze

        # Hockey (+fhl+) positions.
        HOCKEY = {1 => "C", 2 => "LW", 3 => "RW", 4 => "D", 5 => "G"}.freeze

        # Position tables by ESPN's game segment.
        BY_GAME = {"ffl" => FOOTBALL, "fhl" => HOCKEY}.freeze

        module_function

        # The position table for a sport.
        #
        # @param game [Symbol, String] +:hockey+ / +:fhl+ or +:football+ / +:ffl+
        # @return [Hash{Integer => String}] position ID to name, frozen
        # @raise [ArgumentError] for an unknown game
        def for(game)
          BY_GAME.fetch(StatIds.segment(game))
        end

        # @param game [Symbol, String] as {.for}
        # @param id [Integer, String] a position ID; Strings like ESPN's JSON keys work too
        # @return [String] the position's name, or +"position_<id>"+ for an unknown one
        # @raise [ArgumentError] for an unknown game, or an ID that isn't an integer
        def name_for(game, id)
          id = Integer(id)
          self.for(game).fetch(id) { "position_#{id}" }
        end
      end
    end
  end
end
