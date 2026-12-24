# frozen_string_literal: true

module SportsIngest
  module NFL
    # One thing a play did that a consumer may react to (ADR 0169).
    #
    # @!attribute [r] kind
    #   @return [Symbol] one of {KINDS}
    # @!attribute [r] team_id
    #   @return [String] ESPN's ID of the team that gets the credit; for a turnover, the team that
    #     takes the ball
    # @!attribute [r] player
    #   @return [String, nil] who to name, as ESPN writes it (+"DJ Moore"+ for a score,
    #     +"D.Thieneman"+ for a turnover), or +nil+ when the feed has no one
    Mark = Model.define(:kind, :team_id, :player)

    # Reopened so constants and methods resolve inside the class.
    class Mark
      # What a play can be marked as.
      KINDS = %i[touchdown field_goal two_point safety interception fumble_recovery].freeze

      # @param kind [Symbol, String] one of {KINDS}
      # @param team_id [String, Integer] ESPN's team ID
      # @param player [String, nil] who to name
      # @raise [ArgumentError] if a field is the wrong type or out of range
      def initialize(kind:, team_id:, player: nil)
        symbol = kind.to_s.to_sym
        raise ArgumentError, "kind must be one of #{KINDS.join(", ")}, got #{kind.inspect}" unless KINDS.include?(symbol)
        raise ArgumentError, "player must be a String, got #{player.inspect}" unless player.nil? || player.is_a?(String)

        super(kind: symbol, team_id: Identity::PlayerRef.coerce_id(team_id), player: player)
      end
    end
  end
end
