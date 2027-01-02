# frozen_string_literal: true

module SportsIngest
  module NFL
    # One side of a football game: NFL, or college through {SportsIngest::NCAAF}.
    #
    # @!attribute [r] id
    #   @return [String] ESPN's team ID, such as +"6"+
    # @!attribute [r] tri_code
    #   @return [String] ESPN's code, such as +"DAL"+
    # @!attribute [r] score
    #   @return [Integer, nil] points; +nil+ before the game starts
    # @!attribute [r] timeouts
    #   @return [Integer, nil] timeouts left, during play only
    # @!attribute [r] name
    #   @return [String, nil] ESPN's short display name, such as +"Michigan"+ or +"Cowboys"+
    # @!attribute [r] rank
    #   @return [Integer, nil] the college poll rank, 1 to 25; +nil+ when unranked, and in the NFL
    # @!attribute [r] league
    #   @return [Symbol] +:nfl+ or +:ncaaf+
    GameTeam = Model.define(:id, :tri_code, :score, :timeouts, :name, :rank, :league, schema_version: 2)

    # Reopened so methods resolve inside the class.
    class GameTeam
      # @param id [String, Integer] ESPN's team ID
      # @param tri_code [String] ESPN's code
      # @param score [Integer, nil] not negative
      # @param timeouts [Integer, nil] not negative
      # @param name [String, nil] ESPN's short display name
      # @param rank [Integer, nil] positive
      # @param league [Symbol, String] +:nfl+ or +:ncaaf+
      # @raise [ArgumentError] if a field is the wrong type or out of range
      def initialize(id:, tri_code:, score: nil, timeouts: nil, name: nil, rank: nil, league: :nfl)
        self.class.check_integer(:score, score, min: 0, allow_nil: true)
        self.class.check_integer(:timeouts, timeouts, min: 0, allow_nil: true)
        raise ArgumentError, "tri_code must be a String, got #{tri_code.inspect}" unless tri_code.is_a?(String)

        self.class.check_integer(:rank, rank, min: 1, allow_nil: true)
        raise ArgumentError, "name must be a String, got #{name.inspect}" unless name.nil? || name.is_a?(String)
        unless Team::LEAGUES.fetch(:football).include?(league.to_s.to_sym)
          raise ArgumentError, "league must be a football league, got #{league.inspect}"
        end

        super(id: Identity::PlayerRef.coerce_id(id), tri_code: tri_code, score: score, timeouts: timeouts,
              name: name, rank: rank, league: league.to_s.to_sym)
      end

      # @return [Team, nil] the team from the league's football table, or +nil+ for one it doesn't have,
      #   such as an all-star side or a college team outside FBS
      def team
        Teams.find_by_source_id(:espn, id, sport: :football, league: league)
      end
    end
  end
end
