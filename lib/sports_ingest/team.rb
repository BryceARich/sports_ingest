# frozen_string_literal: true

module SportsIngest
  # One team: the canonical source's ID and code (the NHL's for hockey, ESPN's for football) plus
  # names, conference, division, colors, and each source's own codes and IDs for it (ADRs 0016
  # and 0167). Look teams up through {Teams}.
  #
  # Like {Identity::PlayerRef}, IDs are Strings, and the canonical source's entries are filled
  # in from +id+ and +tri_code+, so +source_id(:nhl)+ and +codes_for(:nhl)+ always work.
  #
  # @example
  #   team = SportsIngest::Teams.fetch("T.B")
  #   team.tri_code              # => "TBL"
  #   team.division              # => "Atlantic"
  #   team.codes_for(:espn)      # => ["TB"]
  #   team.codes_for(:advanced_stats) # => ["T.B"]
  #   team.source_id(:espn)      # => "20"
  #   team.colors[:primary]      # => "#002868"
  Team = Model.define(:sport, :league, :id, :tri_code, :name, :place_name, :common_name, :short_name,
    :conference, :division, :colors, :source_ids, :codes, schema_version: 2)

  # Reopened so constants and methods resolve inside the class.
  class Team
    # The source whose IDs and codes are canonical, per sport.
    CANONICAL_SOURCES = {hockey: :nhl, football: :espn}.freeze

    # Each sport's pro league, which a team belongs to unless it says otherwise.
    PRO_LEAGUES = {hockey: :nhl, football: :nfl}.freeze

    # Every league a sport's team can belong to.
    LEAGUES = {hockey: %i[nhl].freeze, football: %i[nfl ncaaf].freeze}.freeze

    # A color: +#+ and six uppercase hex digits.
    COLOR = /\A#[0-9A-F]{6}\z/

    # Fields that must be non-blank Strings.
    TEXT_FIELDS = %i[name place_name common_name conference].freeze

    # @!attribute [r] sport
    #   @return [Symbol] +:hockey+ or +:football+
    # @!attribute [r] league
    #   @return [Symbol] +:nhl+, +:nfl+ or +:ncaaf+
    # @!attribute [r] id
    #   @return [String] the canonical source's team ID, such as +"14"+
    # @!attribute [r] tri_code
    #   @return [String] the canonical source's code, such as +"TBL"+; football has two-letter
    #     codes too, such as +"KC"+
    # @!attribute [r] name
    #   @return [String] the full name, such as +"Tampa Bay Lightning"+
    # @!attribute [r] place_name
    #   @return [String] such as +"Tampa Bay"+
    # @!attribute [r] common_name
    #   @return [String] such as +"Lightning"+
    # @!attribute [r] short_name
    #   @return [String] a short display name: the common name for pro teams, and usually the place
    #     for college ones, such as +"Michigan"+
    # @!attribute [r] conference
    #   @return [String] such as +"Eastern"+, +"AFC"+ or +"SEC"+
    # @!attribute [r] division
    #   @return [String, nil] such as +"Atlantic"+ or +"AFC West"+; +nil+ for a college conference
    #     without divisions
    # @!attribute [r] colors
    #   @return [Hash{Symbol => String}] +:primary+ and +:secondary+, as +"#RRGGBB"+
    # @!attribute [r] source_ids
    #   @return [Hash{Symbol => String}] each source's ID for this team, including the
    #     canonical source's
    # @!attribute [r] codes
    #   @return [Hash{Symbol => Array<String>}] each source's codes for this team, including
    #     the canonical source's tri-code

    # @param sport [Symbol, String] a key of {CANONICAL_SOURCES}
    # @param id [String, Integer] the canonical source's team ID
    # @param tri_code [String] the canonical source's code
    # @param colors [Hash{Symbol, String => String}] +primary+ and +secondary+ as +"#RRGGBB"+
    # @param source_ids [Hash{Symbol, String => String, Integer}] other sources' IDs
    # @param codes [Hash{Symbol, String => Array<String>}] other sources' codes
    # @param league [Symbol, String, nil] +nil+ is the sport's pro league
    # @param short_name [String, nil] +nil+ is the common name
    # @param division [String, nil] required outside college football
    # @param text [Hash{Symbol => String}] +name+, +place_name+, +common_name+ and +conference+
    # @raise [ArgumentError] if the sport is unknown, a field is blank or the wrong type, a color
    #   isn't +#RRGGBB+, a source name isn't lowercase snake_case, or the league isn't the sport's
    def initialize(sport:, id:, tri_code:, colors:, league: nil, short_name: nil, division: nil,
      source_ids: {}, codes: {}, **text)
      sport = Identity::PlayerRef.coerce_sport(sport)
      raise ArgumentError, "no teams for #{sport}" unless CANONICAL_SOURCES.key?(sport)

      canonical = CANONICAL_SOURCES.fetch(sport)
      id = Identity::PlayerRef.coerce_id(id)
      tri_code = self.class.coerce_text(:tri_code, tri_code)
      text = TEXT_FIELDS.to_h { |field| [field, self.class.coerce_text(field, text[field])] }
        .merge(text.except(*TEXT_FIELDS))
      league = league ? self.class.coerce_text(:league, league.to_s).to_sym : PRO_LEAGUES.fetch(sport)
      raise ArgumentError, "no #{sport} league #{league.inspect}" unless LEAGUES.fetch(sport).include?(league)

      division = self.class.coerce_text(:division, division) unless division.nil? && league == :ncaaf
      short_name = short_name.nil? ? text[:common_name] : self.class.coerce_text(:short_name, short_name)
      ids = {canonical => id}.merge(Identity::PlayerRef.coerce_source_ids(source_ids)).sort.to_h
      codes = {canonical => [tri_code]}.merge(
        self.class.coerce_codes(codes, keys: Identity::PlayerRef::SOURCE_NAME, noun: "source") do |source, list|
          raise ArgumentError, "codes[:#{source}] must be an Array, got #{list.class}" unless list.is_a?(Array)

          list.map { |code| self.class.coerce_text(:code, code) }
        end
      ).sort.to_h

      super(sport: sport, league: league, id: id, tri_code: tri_code, short_name: short_name, division: division,
            colors: self.class.coerce_colors(colors), source_ids: ids, codes: codes, **text)
    end

    # This team's ID in one source.
    #
    # @param source [Symbol, String] a source name, such as +:espn+
    # @return [String, nil] the ID, or +nil+ if the table has none for that source
    def source_id(source)
      source_ids[source.to_sym]
    end

    # This team's codes in one source.
    #
    # @param source [Symbol, String] a source name, such as +:advanced_stats+
    # @return [Array<String>] the codes; empty if the table has none for that source
    def codes_for(source)
      codes.fetch(source.to_sym, [])
    end

    class << self
      # @api private
      # @param field [Symbol]
      # @param value [String]
      # @return [String] the value, stripped
      # @raise [ArgumentError] if it isn't a non-blank String
      def coerce_text(field, value)
        raise ArgumentError, "#{field} must be a String, got #{value.class}" unless value.is_a?(String)
        raise ArgumentError, "#{field} can't be blank" if value.strip.empty?

        value.strip
      end

      # @api private
      # @param colors [Hash{Symbol, String => String}]
      # @return [Hash{Symbol => String}] +:primary+ and +:secondary+, uppercased
      # @raise [ArgumentError] if either is missing or isn't +#RRGGBB+
      def coerce_colors(colors)
        raise ArgumentError, "colors must be a Hash, got #{colors.class}" unless colors.is_a?(Hash)

        colors = colors.transform_keys(&:to_sym)
        %i[primary secondary].to_h do |key|
          color = colors[key].to_s.upcase
          raise ArgumentError, "colors[:#{key}] must look like #RRGGBB, got #{colors[key].inspect}" unless COLOR.match?(color)

          [key, color]
        end
      end
    end
  end
end
