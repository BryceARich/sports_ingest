# frozen_string_literal: true

module SportsIngest
  module NFL
    # One side of an NFL game.
    #
    # @!attribute [r] id
    #   @return [String] ESPN's team ID, such as +"6"+
    # @!attribute [r] tri_code
    #   @return [String] ESPN's code, such as +"DAL"+
    # @!attribute [r] score
    #   @return [Integer, nil] points; +nil+ before the game starts
    # @!attribute [r] timeouts
    #   @return [Integer, nil] timeouts left, during play only
    GameTeam = Model.define(:id, :tri_code, :score, :timeouts)

    # Reopened so methods resolve inside the class.
    class GameTeam
      # @param id [String, Integer] ESPN's team ID
      # @param tri_code [String] ESPN's code
      # @param score [Integer, nil] not negative
      # @param timeouts [Integer, nil] not negative
      # @raise [ArgumentError] if a field is the wrong type or out of range
      def initialize(id:, tri_code:, score: nil, timeouts: nil)
        self.class.check_integer(:score, score, min: 0, allow_nil: true)
        self.class.check_integer(:timeouts, timeouts, min: 0, allow_nil: true)
        raise ArgumentError, "tri_code must be a String, got #{tri_code.inspect}" unless tri_code.is_a?(String)

        super(id: Identity::PlayerRef.coerce_id(id), tri_code: tri_code, score: score, timeouts: timeouts)
      end

      # @return [Team, nil] the team from the football table, or +nil+ for one it doesn't have,
      #   such as an all-star side
      def team
        Teams.find_by_source_id(:espn, id, sport: :football)
      end
    end
  end
end
