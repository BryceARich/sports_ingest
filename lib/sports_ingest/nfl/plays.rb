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

      def parse(summary, game_id)
        sides = summary.fetch("header").fetch("competitions").fetch(0).fetch("competitors")
          .to_h { |side| [side.fetch("homeAway"), side.fetch("id").to_s] }
        teams = {home: sides.fetch("home"), away: sides.fetch("away")}
        scorers = (summary["scoringPlays"] || []).to_h { |play| [play.fetch("id"), play.fetch("text")] }
        score = {home: 0, away: 0}

        raw_plays(summary).map do |raw|
          after = {home: Integer(raw.fetch("homeScore")), away: Integer(raw.fetch("awayScore"))}
          play = build(raw, after, marks(raw, score, after, teams, scorers[raw.fetch("id")]))
          score = after
          play
        end
      rescue IndexError, TypeError, NoMethodError, ArgumentError => e
        raise SourceChangedError.new("NFL game #{game_id}'s plays aren't shaped as expected: #{e.message}",
          source: Client::SOURCE)
      end

      # Finished drives plus the one in progress, each play once, in ESPN's order.
      def raw_plays(summary)
        drives = summary["drives"] || {}
        all = [*drives["previous"], drives["current"]].compact.flat_map { |drive| drive["plays"] || [] }
        all.to_h { |play| [play.fetch("id"), play] }.values.sort_by { |play| Integer(play.fetch("sequenceNumber"), 10) }
      end

      def build(raw, score, marks)
        start = raw["start"] || {}
        down = start["down"]
        down = nil unless (1..4).cover?(down)
        yards = start["yardsToEndzone"]
        yards = nil unless down && (1..100).cover?(yards)
        clock = raw.dig("clock", "displayValue")

        Play.new(
          id: raw.fetch("id").to_s, sequence: Integer(raw.fetch("sequenceNumber"), 10),
          quarter: Integer(raw.fetch("period").fetch("number")),
          seconds_remaining: clock && seconds(clock),
          type_id: raw.fetch("type").fetch("id").to_s, type: raw.fetch("type").fetch("text"),
          text: raw["text"].to_s, team_id: start.dig("team", "id")&.to_s,
          down: down, distance: down && start["distance"], yards_to_endzone: yards,
          home_score: score[:home], away_score: score[:away], marks: marks
        )
      end

      def seconds(clock)
        minutes, secs = clock.split(":", 2).map { |part| Float(part) }
        secs ? (minutes * 60 + secs).to_i : minutes.to_i
      end

      def marks(raw, before, after, teams, scoring_text)
        ruling = raw["text"].to_s.split("the play was REVERSED.").last.to_s
        scores = score_marks(raw, before, after, teams, ruling, scoring_text)
        turnover = turnover_mark(raw, teams, ruling, scores)
        [turnover, *scores].compact
      end

      def score_marks(raw, before, after, teams, ruling, scoring_text)
        return [] unless raw["scoringPlay"]

        side = %i[home away].max_by { |s| after[s] - before[s] }
        points = after[side] - before[side]
        team = teams[side]
        name = scoring_text && scoring_text[/\A(.+?) \d+ Y(?:ar)?ds? /i, 1]

        case points
        when 6.. then [Mark.new(kind: :touchdown, team_id: team, player: name), two_point(raw, team, scoring_text)]
        when 3 then [Mark.new(kind: :field_goal, team_id: team, player: name)]
        when 2 then [ruling.match?(/TWO-POINT|CONVERSION/i) ? Mark.new(kind: :two_point, team_id: team) : Mark.new(kind: :safety, team_id: team)]
        else []
        end.compact
      end

      def two_point(raw, team, scoring_text)
        return unless raw.dig("pointAfterAttempt", "value") == 2

        name = scoring_text && scoring_text[/\((?:.+? Pass to )?(.+?) (?:Run )?for (?:a )?Two-Point/i, 1]
        Mark.new(kind: :two_point, team_id: team, player: name)
      end

      def turnover_mark(raw, teams, ruling, scores)
        type = raw.fetch("type").fetch("id").to_s
        from = raw.dig("start", "team", "id")&.to_s
        to = raw.dig("end", "team", "id")&.to_s
        touchdown = scores.find { |mark| mark.kind == :touchdown }

        if INTERCEPTION_TYPES.include?(type)
          team = touchdown&.team_id || defense(raw) || to
          kind = :interception
          player = ruling[/INTERCEPTED by (#{NAME})/o, 1]
        elsif FUMBLE_LOST_TYPES.include?(type) || kicker_recovered?(type, ruling, from, to)
          team = touchdown&.team_id || to
          kind = :fumble_recovery
          player = ruling.scan(/recovered by [A-Z]{2,3}-(#{NAME})/io).flatten.last
        end
        return unless team && teams.value?(team)

        Mark.new(kind: kind, team_id: team, player: player&.delete_suffix("."))
      end

      # A player as play text writes one, such as +D.Thieneman+ or +A.St. Brown+.
      NAME = /[A-Z][a-z]?\.(?:St\. )?[\w'-]+/
      private_constant :NAME

      def kicker_recovered?(type, ruling, from, to)
        KICK_TYPES.include?(type) && !from.nil? && from == to &&
          ruling.match?(/FUMBLES|MUFF/) && ruling.match?(/recovered by/i)
      end

      def defense(raw)
        raw["teamParticipants"]&.find { |side| side["type"] == "defense" }&.fetch("id")&.to_s
      end
    end
  end
end
