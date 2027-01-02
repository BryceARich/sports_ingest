# frozen_string_literal: true

module SportsIngest
  module NFL
    # The current NFL week's games, from one request to +/scoreboard+ (ADR 0168). ESPN decides
    # which week is current.
    class Scoreboard
      # Seconds the default client keeps a scoreboard fresh in the raw cache, under the shortest
      # {PollInterval}.
      TTL = 5

      # @param client [Client, nil] what ESPN is read through; +nil+ means a new {Client} with a
      #   {TTL}-second raw-cache TTL
      def initialize(client: nil)
        @client = client || Client.new(ttl: TTL)
      end

      # This week's games.
      #
      # @return [Array<GameScore>] sorted by start time; empty when ESPN lists none
      # @raise [SourceChangedError] if the payload isn't shaped as expected
      # @raise [HTTPError, ParseError] as {Client#get_json} does
      def current
        games(@client.get_json("scoreboard"))
      end

      # @return [String]
      def inspect
        "#<#{self.class.name}>"
      end

      private

      def league
        :nfl
      end

      def games(payload)
        events = payload.fetch("events")
        raise TypeError, "events is a #{events.class}, not an Array" unless events.is_a?(Array)

        events.map { |event| GameScore.parse(event, league: league) }.sort_by { |game| [game.start_time, game.id] }
      rescue KeyError, TypeError, NoMethodError => e
        raise SourceChangedError.new("#{league.upcase} scores aren't shaped as expected: #{e.message}", source: league)
      end
    end
  end
end
