# frozen_string_literal: true

module SportsIngest
  module ESPN
    # Maps ESPN player IDs to canonical player refs (ADR 0038).
    #
    # - **Hockey:** the canonical ID is the NHL's, and ESPN's ID appears on no NHL record, so each
    #   player goes through {Identity::Matcher} with ESPN's position and team. Build the matcher
    #   from every NHL roster, so tier 4 can trust the pool holds every namesake.
    # - **Football:** the canonical ID is nflverse's GSIS ID, looked up from ESPN's ID through
    #   {Nflverse::IdMap} (ADR 0043). The table is passed in, so loading ESPN doesn't load nflverse.
    #
    # A record that doesn't map comes back unmatched, never guessed: see {Identity::Match}.
    #
    # @example Hockey, from the NHL rosters
    #   rosters = SportsIngest::NHL::Rosters.new
    #   known = SportsIngest::Teams.all.flat_map { |team| rosters.fetch(team) }
    #   map = SportsIngest::ESPN::PlayerMap.new(game: :hockey, matcher: SportsIngest::Identity::Matcher.new(known))
    #   map.match(stats_line).ref&.canonical_id # => "8478402"
    #
    # @example Football, from the nflverse players table
    #   map = SportsIngest::ESPN::PlayerMap.new(game: :football, id_map: SportsIngest::Nflverse::IdMap.new)
    #   map.match(stats_line).ref&.canonical_id # => "00-0036389"
    class PlayerMap
      # ESPN's +defaultPositionId+ for hockey, as the matcher's position codes. ESPN's numbering is
      # not checked against a live payload (see +docs/sources/espn.md+); the matcher compares only
      # the position group, so C, LW and RW are all forwards.
      HOCKEY_POSITIONS = {1 => "C", 2 => "LW", 3 => "RW", 4 => "D", 5 => "G"}.freeze

      # The games this map knows how to resolve.
      GAMES = %i[hockey football].freeze

      # @return [Symbol] +:hockey+ or +:football+
      attr_reader :game

      # @param game [Symbol, String] +:hockey+ or +:football+
      # @param matcher [Identity::Matcher, nil] required for hockey; its sport must be hockey
      # @param id_map [#gsis_id, nil] required for football; answers +gsis_id(source:, id:)+ as
      #   {Nflverse::IdMap} does
      # @raise [ArgumentError] if +game+ isn't supported, or the matcher or ID table it needs is
      #   missing (or the matcher is for another sport)
      def initialize(game:, matcher: nil, id_map: nil)
        @game = game.to_sym
        raise ArgumentError, "game must be one of #{GAMES.join(", ")}, got #{game.inspect}" unless GAMES.include?(@game)

        if @game == :hockey
          raise ArgumentError, "hockey needs a matcher" if matcher.nil?
          raise ArgumentError, "the matcher is for #{matcher.sport}, not hockey" unless matcher.sport == :hockey
        elsif id_map.nil?
          raise ArgumentError, "football needs an id_map (Nflverse::IdMap)"
        end

        @matcher = matcher
        @id_map = id_map
      end

      # Resolves one ESPN player.
      #
      # @param player [#player_id, #full_name, #pro_team_id, #default_position_id] an
      #   {Read::PlayerStats} or {Read::RosterEntry}; +pro_team_id+ and +default_position_id+ may be +nil+
      # @return [Identity::Match] matched (with ESPN's ID on the ref) or unmatched; an unmatched
      #   result says why in +detail+
      # @raise [ArgumentError] if the matcher rejects the record (for example a name with no letters)
      def match(player)
        return unmatched("ESPN player #{player.player_id} has no name") if player.full_name.to_s.strip.empty?

        (game == :hockey) ? match_hockey(player) : match_football(player)
      end

      # The NHL birth date of an ESPN hockey player, through the same match as {#match}.
      #
      # ESPN carries no birth date, so the player is matched first (an ESPN ID alone can't be
      # looked up, since it's on no NHL record). Hockey only.
      #
      # Build the matcher from every NHL roster. Any match counts, even a low-confidence one, so
      # call {#match} first when that matters.
      #
      # @param player [#player_id, #full_name, #pro_team_id, #default_position_id] as {#match} takes
      # @return [Date, nil] the matched player's birth date; +nil+ if the player is unmatched, the
      #   NHL has no birth date for them, or the matched player isn't among the matcher's known
      #   players (an override can name one)
      # @raise [ArgumentError] if this map is for football, or the matcher rejects the record
      # @example
      #   map.birth_date(stats_line) # => #<Date: 1997-01-13>
      def birth_date(player)
        raise ArgumentError, "birth dates come from the NHL, so this is hockey only (map is for #{game})" unless game == :hockey

        ref = match(player).ref
        ref && @matcher.birth_date_for(ref.canonical_id)
      end

      # Resolves many ESPN players, in order.
      #
      # @param players [Enumerable] as {#match} takes
      # @return [Array<Identity::Match>] one result per player, in order
      def match_all(players)
        players.map { |player| match(player) }
      end

      # @return [String] a summary that never includes the matcher's players or the table
      def inspect
        "#<#{self.class.name} game=#{game.inspect}>"
      end

      private

      def match_hockey(player)
        team = Teams.find_by_source_id(:espn, player.pro_team_id)&.tri_code
        @matcher.match(source: :espn, id: player.player_id, name: player.full_name,
          position: HOCKEY_POSITIONS[player.default_position_id], team: team)
      end

      def match_football(player)
        gsis_id = @id_map.gsis_id(source: :espn, id: player.player_id)
        return unmatched("no nflverse GSIS ID for ESPN ID #{player.player_id} (none, or shared by several)") unless gsis_id

        ref = Identity::PlayerRef.new(sport: :football, canonical_id: gsis_id, source_ids: {espn: player.player_id})
        Identity::Match.new(ref: ref, reason: :source_id, detail: "nflverse players table: ESPN ID #{player.player_id}")
      end

      def unmatched(detail)
        Identity::Match.new(ref: nil, reason: :no_match, detail: detail)
      end
    end
  end
end
