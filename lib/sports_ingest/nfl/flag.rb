# frozen_string_literal: true

module SportsIngest
  module NFL
    # One penalty flag on a play (ADR 0185). A play can have several.
    #
    # A flag whose words couldn't be read has only its +text+; every other field is +nil+.
    #
    # @!attribute [r] infraction
    #   @return [String, nil] a key for what it was, such as +"offensive-holding"+
    # @!attribute [r] name
    #   @return [String, nil] the same as ESPN writes it, such as +"Offensive Holding"+
    # @!attribute [r] team_id
    #   @return [String, nil] ESPN's ID of the team it was against; +nil+ if the text's code is neither team's
    # @!attribute [r] player
    #   @return [String, nil] who committed it, such as +"D.Slaughter"+; +nil+ for a team penalty
    # @!attribute [r] status
    #   @return [Symbol, nil] one of {STATUSES}
    # @!attribute [r] yards
    #   @return [Integer, nil] the yards enforced, so less than the rule's when it was half the distance;
    #     +nil+ unless accepted, and for a kickoff foul, which only says where the ball goes
    # @!attribute [r] text
    #   @return [String] the words the flag was read from
    Flag = Model.define(:infraction, :name, :team_id, :player, :status, :yards, :text)

    # Reopened so constants and methods resolve inside the class.
    class Flag
      # What can happen to a flag.
      STATUSES = %i[accepted declined offsetting superseded].freeze

      # @param text [String] the words the flag was read from
      # @param status [Symbol, String, nil] one of {STATUSES}
      # @raise [ArgumentError] if a field is the wrong type or out of range
      def initialize(text:, infraction: nil, name: nil, team_id: nil, player: nil, status: nil, yards: nil)
        symbol = status&.to_s&.to_sym
        raise ArgumentError, "status must be one of #{STATUSES.join(", ")}, got #{status.inspect}" if symbol && !STATUSES.include?(symbol)
        raise ArgumentError, "yards must be an Integer of at least 0, got #{yards.inspect}" if yards && !(yards.is_a?(Integer) && yards >= 0)

        raise ArgumentError, "text must be a String, got #{text.inspect}" unless text.is_a?(String)

        {infraction: infraction, name: name, player: player}.compact.each do |field, value|
          raise ArgumentError, "#{field} must be a String, got #{value.inspect}" unless value.is_a?(String)
        end

        super(infraction: infraction, name: name, team_id: team_id && Identity::PlayerRef.coerce_id(team_id),
              player: player, status: symbol, yards: yards, text: text)
      end

      # @return [Boolean] whether the flag's words were read
      def recognized?
        !status.nil?
      end
    end
  end
end
