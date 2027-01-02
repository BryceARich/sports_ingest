# frozen_string_literal: true

module SportsIngest
  module NCAAF
    # A college game's plays. Turnovers are marked by {NFL::Plays}'s rules, reading college's play
    # types and text. Scores are marked from
    # the summary's +scoringPlays+, because a college play's running score isn't reliable: in overtime
    # it can already hold a later score (ADR 0188).
    class Plays < NFL::Plays
      # @param client [Client, nil] what ESPN is read through; +nil+ means a new {Client} with a
      #   {NFL::Plays::TTL}-second raw-cache TTL
      def initialize(client: nil)
        super(client: client || Client.new(ttl: TTL))
      end

      private

      # College play text writes penalties its own way, which isn't read.
      def flags(_raw, _codes)
        []
      end

      def source
        :ncaaf
      end

      # College also has a plain "Interception" type.
      def interception_types
        [*INTERCEPTION_TYPES, "63"]
      end

      def kick_play?(type, ruling)
        super || ruling.match?(/\b(?:punt|kickoff) \d+ yards/i)
      end

      # College text writes "fumbled" and "muffed" in lower case.
      def loose_ball?(ruling)
        ruling.match?(/fumble|muff/i) && ruling.match?(/recovered by/i)
      end

      # College writes the call that stands first, then "CALL OVERTURNED. (Original Play: ...)".
      def ruling_of(text)
        return super unless text.include?("CALL OVERTURNED")

        [text.split("(Original Play:", 2).first, true]
      end

      def intercepted?(ruling)
        ruling.match?(/intercepted/i)
      end

      def interceptor(ruling)
        ruling[/intercepted by (?:#\d+ )?([A-Z][a-z]*\. ?[A-Z][\w'-]+)/i, 1]
      end

      def recoverer(ruling)
        ruling.scan(/recovered by [A-Z&-]{2,4} (?:#\d+ )?([A-Z][a-z]*\. ?[A-Z][\w'-]+)/).flatten.last
      end

      def score_marks(raw, before, after, teams, ruling, scoring)
        # A scoring play ESPN left out of +scoringPlays+ is read from the running score, as the NFL's are.
        if raw["scoringPlay"] && !scoring
          Kernel.warn("sports_ingest: NCAAF play #{raw["id"]} scores but isn't in scoringPlays; marked from the score")
          return super
        end

        team = scoring&.dig("team", "id")&.to_s
        return [] unless team && teams.value?(team)

        text = scoring["text"].to_s
        case scoring.dig("scoringType", "name") || scoring.dig("type", "text")
        when "touchdown" then [mark(:touchdown, team, scorer(text)), conversion(team, text)].compact
        when "field-goal" then [mark(:field_goal, team, scorer(text))]
        when "safety" then [mark(:safety, team)]
        when /two.point/i then [mark(:two_point, team, receiver(text))]
        else []
        end
      end

      def mark(kind, team, player = nil)
        NFL::Mark.new(kind: kind, team_id: team, player: player)
      end

      # A two-point try made after a touchdown is written inside the touchdown's text.
      def conversion(team, text)
        return unless text.match?(/for (?:a )?Two-Point Conversion\)/i)

        mark(:two_point, team, receiver(text[/\(([^()]*)\)\z/, 1].to_s))
      end

      def scorer(text)
        text[/\A(.+?) \d+ Y(?:ar)?ds? /i, 1]
      end

      def receiver(text)
        text[/(?:\A|Pass to )((?:(?!Pass to ).)+?) (?:Run )?for (?:a )?Two-Point/i, 1]
      end
    end
  end
end
