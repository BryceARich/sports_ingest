# frozen_string_literal: true

module SportsIngest
  module NFL
    # A game's plays, from one request to +/summary+ (ADR 0169).
    #
    # Scores are marked from the change in the score, and turnovers from the play type and the
    # final ruling in the text, so an overturned call marks only what stood.
    class Plays
      # Seconds the default client keeps a summary fresh in the raw cache.
      TTL = 5

      # Play types that are a return of an interception, with or without a touchdown.
      INTERCEPTION_TYPES = %w[26 36].freeze

      # Play types that are a fumble recovered by the other side.
      FUMBLE_LOST_TYPES = %w[29 39].freeze

      # Kickoffs and punts, where the kicking team recovering a loose ball leaves possession
      # where it started.
      KICK_TYPES = %w[12 52 53].freeze

      # @param client [Client, nil] what ESPN is read through; +nil+ means a new {Client} with a
      #   {TTL}-second raw-cache TTL
      def initialize(client: nil)
        @client = client || Client.new(ttl: TTL)
      end

      # One game's plays so far, or all of them once it's over.
      #
      # @param game_id [String, Integer] ESPN's event ID, {GameScore#id}
      # @return [Array<Play>] in game order; empty before the first play
      # @raise [ArgumentError] if +game_id+ isn't digits
      # @raise [SourceChangedError] if the payload isn't shaped as expected
      # @raise [NotFound, HTTPError, ParseError] as {Client#get_json} does
      def of(game_id)
        id = game_id.to_s
        raise ArgumentError, "game_id must be ESPN's numeric event ID, got #{game_id.inspect}" unless id.match?(/\A\d+\z/)

        parse(@client.get_json("summary?event=#{id}"), id)
      end

      # @return [String]
      def inspect
        "#<#{self.class.name}>"
      end

      private

      # What college football reads differently (NCAAF::Plays).
      def source
        :nfl
      end

      def interception_types
        INTERCEPTION_TYPES
      end

      def kick_play?(type, ruling)
        KICK_TYPES.include?(type) || ruling.match?(/\b(?:punts|kicks)\b/)
      end

      def loose_ball?(ruling)
        ruling.match?(/FUMBLES|MUFF/) && ruling.match?(/recovered by/i)
      end

      def interceptor(ruling)
        ruling[/INTERCEPTED by (#{NAME})/o, 1]
      end

      def recoverer(ruling)
        ruling.scan(/recovered by [A-Z]{2,3}-(#{NAME})/io).flatten.last
      end

      # The words that stand for the play, and whether a review changed the call.
      def ruling_of(text)
        return [text, false] unless text.include?(REVERSAL)

        [text.split(REVERSAL, -1).last.delete_prefix("."), true]
      end

      def intercepted?(ruling)
        ruling.include?("INTERCEPTED")
      end

      def parse(summary, game_id)
        sides = summary.fetch("header").fetch("competitions").fetch(0).fetch("competitors")
          .to_h { |side| [side.fetch("homeAway"), side.fetch("id").to_s] }
        teams = {home: sides.fetch("home"), away: sides.fetch("away")}
        codes = summary["header"]["competitions"][0]["competitors"]
          .to_h { |side| [side["id"].to_s, side.dig("team", "abbreviation")] }
        scorers = (summary["scoringPlays"] || []).to_h { |play| [play["id"], play] }
        score = {home: 0, away: 0}

        raw_plays(summary).map do |raw|
          after = {home: Integer(raw.fetch("homeScore")), away: Integer(raw.fetch("awayScore"))}
          play = build(raw, after, marks(raw, score, after, teams, codes, scorers[raw.fetch("id")]), flags(raw, codes))
          score = after
          play
        end
      rescue IndexError, TypeError, NoMethodError, ArgumentError => e
        raise SourceChangedError.new("#{source.upcase} game #{game_id}'s plays aren't shaped as expected: #{e.message}",
          source: source)
      end

      # Finished drives plus the one in progress, each play once, in ESPN's order.
      def raw_plays(summary)
        drives = summary["drives"] || {}
        all = [*drives["previous"], drives["current"]].compact.flat_map { |drive| drive["plays"] || [] }
        all.to_h { |play| [play.fetch("id"), play] }.values.sort_by { |play| Integer(play.fetch("sequenceNumber"), 10) }
      end

      def build(raw, score, marks, flags)
        start = raw["start"] || {}
        down = in_range(start["down"], 1..4)
        distance = in_range(start["distance"], 0..)
        yards = in_range(start["yardsToEndzone"], 1..100)
        clock = raw.dig("clock", "displayValue")

        Play.new(
          id: raw.fetch("id").to_s, sequence: Integer(raw.fetch("sequenceNumber"), 10),
          quarter: Integer(raw.fetch("period").fetch("number")),
          seconds_remaining: seconds(clock),
          type_id: raw.fetch("type").fetch("id").to_s, type: raw.fetch("type").fetch("text"),
          text: raw["text"].to_s, team_id: start.dig("team", "id")&.to_s,
          down: down, distance: down && distance, yards_to_endzone: down && yards,
          home_score: score[:home], away_score: score[:away], marks: marks, flags: flags
        )
      end

      # As {GameScore}: a number out of range reads as nil, and one that changed type raises.
      def in_range(value, range)
        return nil if value.nil?
        raise TypeError, "#{value.inspect} is not an Integer" unless value.is_a?(Integer)

        value if range.cover?(value)
      end

      # +M:SS+, or bare seconds; nil for anything unreadable, such as +"--"+.
      def seconds(clock)
        return nil if clock.nil?
        raise TypeError, "the clock is a #{clock.class}" unless clock.is_a?(String)

        match = clock.match(/\A(?:(\d+):)?(\d+)(?:\.\d+)?\z/)
        match && match[1].to_i * 60 + match[2].to_i
      end

      def marks(raw, before, after, teams, codes, scoring)
        text = raw["text"].to_s
        ruling, reversed = ruling_of(text)
        scores = score_marks(raw, before, after, teams, ruling, scoring)
        turnover = turnover_mark(raw, teams, codes, ruling, reversed, scores)
        [turnover, *scores].compact
      end

      # Every flag in the final ruling's words. ESPN's own +penalty+ field names only one, and no team.
      def flags(raw, codes)
        ruling, = ruling_of(raw["text"].to_s)
        # A side with no abbreviation must not catch every unknown code.
        ids = codes.compact.invert
        ruling.split(FLAG_START).drop(1).map { |words| flag(words.strip, ids) }
      end

      def flag(words, ids)
        text = "Penalty on #{words}"
        match = words.match(FLAG)
        return Flag.new(text: text) unless match

        code = match[:code].upcase
        yards = match[:yards]
        Flag.new(text: text, infraction: match[:name].downcase.gsub(/[^a-z0-9]+/, "-").delete_suffix("-"), name: match[:name],
          team_id: ids[TEXT_CODES.fetch(code, code)] || ids[code], player: match[:player],
          status: match[:outcome] ? match[:outcome].downcase.to_sym : :accepted, yards: yards && Integer(yards, 10))
      end

      # Where each flag's words begin.
      FLAG_START = /penalty on /i
      private_constant :FLAG_START

      # A flag after {FLAG_START}: the team, its player if one is named, the infraction and what came of it.
      # A kickoff foul says where the ball goes (+"placed at"+) in place of yards.
      FLAG = /\A(?<code>[A-Z]{2,4})(?:-(?<player>[^,]+?))?, (?<name>[^,]+?), (?:(?<outcome>declined|offsetting|superseded)|(?<placed>placed at)|(?<yards>\d+) yards?)\b/i
      private_constant :FLAG

      # What ESPN writes between an overturned ruling and the one that stands.
      REVERSAL = "the play was REVERSED"
      private_constant :REVERSAL

      # +scoring+ is this play's entry in the summary's +scoringPlays+, or nil.
      def score_marks(raw, before, after, teams, ruling, scoring)
        return [] unless raw["scoringPlay"]

        scoring_text = scoring && scoring["text"]

        side = %i[home away].max_by { |s| after[s] - before[s] }
        points = after[side] - before[side]
        team = teams[side]
        name = scoring_text && scoring_text[/\A(.+?) \d+ Y(?:ar)?ds? /i, 1]

        case points
        when 6.. then [Mark.new(kind: :touchdown, team_id: team, player: name), two_point(raw, team, points, scoring_text)]
        when 3 then [Mark.new(kind: :field_goal, team_id: team, player: name)]
        when 2 then [ruling.match?(/TWO-POINT|CONVERSION/i) ? Mark.new(kind: :two_point, team_id: team) : Mark.new(kind: :safety, team_id: team)]
        else []
        end.compact
      end

      def two_point(raw, team, points, scoring_text)
        return unless points == 8 || raw.dig("pointAfterAttempt", "value") == 2

        name = scoring_text && scoring_text[/\((?:.+? Pass to )?(.+?) (?:Run )?for (?:a )?Two-Point/i, 1]
        Mark.new(kind: :two_point, team_id: team, player: name)
      end

      # After a reversal the play type may describe the overturned ruling, so only the final
      # ruling's words count.
      def turnover_mark(raw, teams, codes, ruling, reversed, scores)
        type = raw.fetch("type").fetch("id").to_s
        from = raw.dig("start", "team", "id")&.to_s
        to = raw.dig("end", "team", "id")&.to_s
        scorer = scores.find { |mark| mark.kind == :touchdown }&.team_id

        if reversed ? intercepted?(ruling) : interception_types.include?(type)
          team = defense(raw) || to
          kind = :interception
          player = interceptor(ruling)
        else
          team = fumble_winner(type, ruling, reversed, from, to, scorer, codes[from])
          kind = :fumble_recovery
          player = recoverer(ruling)
        end
        return unless team && teams.value?(team)

        Mark.new(kind: kind, team_id: team, player: player&.delete_suffix("."))
      end

      # The team that took a fumble or muff from the side that had it, or +nil+.
      def fumble_winner(type, ruling, reversed, from, to, scorer, offense)
        loose = loose_ball?(ruling)
        return if reversed && !loose

        # A kick is lost only if the kicking team gets it back, which leaves possession where it
        # started.
        if kick_play?(type, ruling)
          return (loose && !from.nil? && (from == to || from == scorer)) ? from : nil
        end
        return unless reversed ? loose : FUMBLE_LOST_TYPES.include?(type)

        return scorer if scorer && scorer != from

        # A turnover on downs also moves the ball, so the side named as recovering has to differ.
        recovered = ruling.scan(/recovered by ([A-Z]{2,3})-/i).flatten.last&.upcase
        return if recovered && TEXT_CODES.fetch(recovered, recovered) == offense

        (to == from) ? nil : to
      end

      # Codes play text writes differently from the team's own.
      TEXT_CODES = {"ARZ" => "ARI", "BLT" => "BAL", "CLV" => "CLE", "HST" => "HOU", "LA" => "LAR", "WAS" => "WSH"}.freeze
      private_constant :TEXT_CODES

      # A player as play text writes one, such as +D.Thieneman+ or +A.St. Brown+.
      NAME = /[A-Z][a-z]?\.(?:St\. )?[\w'-]+/
      private_constant :NAME

      def defense(raw)
        raw["teamParticipants"]&.find { |side| side["type"] == "defense" }&.fetch("id")&.to_s
      end
    end
  end
end
