# frozen_string_literal: true

module SportsIngest
  module NHL
    # A game's plays, from +/gamecenter/{id}/play-by-play+ (ADR 0170).
    #
    # {#payload} is the NHL's answer as it came, for a consumer to save; {.parse} reads it, or a saved
    # copy of it, into {Play}s. The default client keeps entries fresh for {Scoreboard::TTL} seconds.
    #
    # Assumed, not yet seen live: a play keeps its ID when the NHL corrects it (a changed scorer or
    # clock), and an overturned goal leaves the list, so the scores after it no longer count it.
    #
    # @example Save a game and read it back
    #   payload = SportsIngest::NHL.play_by_play(2026020378)
    #   File.write("2026020378.json", JSON.generate(payload))
    #   SportsIngest::NHL::Plays.parse(JSON.parse(File.read("2026020378.json"))).select(&:goal?)
    class Plays
      # @param client [Client, nil] what the NHL is read through; +nil+ means a new {Client} that keeps
      #   entries fresh for {Scoreboard::TTL} seconds
      def initialize(client: nil)
        @client = client || Client.new(ttl: Scoreboard::TTL)
      end

      # One game's play-by-play as the NHL sends it.
      #
      # @param game_id [Integer, String] the NHL game ID, all digits
      # @return [Hash] the parsed JSON
      # @raise [ArgumentError] if +game_id+ isn't all digits
      # @raise [NotFound] if the NHL has no such game
      # @raise [HTTPError, ParseError] if the request fails
      def payload(game_id)
        id = game_id.to_s
        raise ArgumentError, "game_id must be all digits, got #{game_id.inspect}" unless id.match?(/\A\d+\z/)

        @client.get_json("gamecenter/#{id}/play-by-play")
      end

      # One game's plays so far.
      #
      # @param game_id [Integer, String] the NHL game ID, all digits
      # @return [Array<Play>] in game order; empty before the first play
      # @raise [ArgumentError] if +game_id+ isn't all digits
      # @raise [NotFound] if the NHL has no such game
      # @raise [SourceChangedError] if the payload isn't shaped as expected
      # @raise [HTTPError, ParseError] if the request fails
      def of(game_id)
        self.class.parse(payload(game_id))
      end

      class << self
        # The plays in one play-by-play payload, fresh or saved.
        #
        # @param payload [Hash] the parsed +/gamecenter/{id}/play-by-play+ JSON, with String keys
        # @return [Array<Play>] in game order
        # @raise [SourceChangedError] if the payload isn't shaped as expected
        def parse(payload)
          plays = payload.fetch("plays")
          raise TypeError, "plays is a #{plays.class}, not an Array" unless plays.is_a?(Array)

          teams = sides(payload)
          score = {home_score: 0, away_score: 0}
          plays.sort_by { |play| play.fetch("sortOrder") }.map do |play|
            details = play["details"] || {}
            score = score_after(play, details, score)
            play_from(play, details, teams, score)
          end
        rescue ArgumentError, KeyError, TypeError, NoMethodError => e
          id = payload["id"] if payload.is_a?(Hash)
          raise SourceChangedError.new("NHL play-by-play for game #{id.inspect} isn't shaped as expected: #{e.message}",
            source: Client::SOURCE)
        end

        private

        def sides(payload)
          %i[home away].to_h do |side|
            team = payload.fetch("#{side}Team")
            [team.fetch("id"), {side: side, team: team.fetch("abbrev")}]
          end
        end

        def score_after(play, details, score)
          return score unless play.fetch("typeDescKey") == "goal" && play.fetch("periodDescriptor").fetch("periodType") != "SO"

          {home_score: details.fetch("homeScore"), away_score: details.fetch("awayScore")}
        end

        # The details of a penalty that was called; a delayed one has none yet.
        def penalty(play, details)
          return {} unless play.fetch("typeDescKey") == "penalty"

          {infraction: present(details["descKey"]), severity: present(details["typeCode"]),
           penalty_minutes: details["duration"], penalized_player_id: details["committedByPlayerId"]}
        end

        # An empty detail is no detail, not a changed source that would lose the whole game.
        def present(value)
          value unless value == ""
        end

        def play_from(play, details, teams, score)
          descriptor = play.fetch("periodDescriptor")
          team_id = details["eventOwnerTeamId"]
          owner = teams.fetch(team_id, {side: nil, team: nil})
          Play.new(
            id: play.fetch("eventId"), sequence: play.fetch("sortOrder"), period: descriptor.fetch("number"),
            period_type: descriptor.fetch("periodType"), time_in_period: play.fetch("timeInPeriod"),
            clock: play.fetch("timeRemaining"), type: play.fetch("typeDescKey"), team_id: team_id,
            scorer_id: details["scoringPlayerId"], **owner, **score, **penalty(play, details)
          )
        end
      end
    end
  end
end
