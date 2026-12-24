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
        events = @client.get_json("scoreboard").fetch("events")
        raise TypeError, "events is a #{events.class}, not an Array" unless events.is_a?(Array)

        events.map { |event| GameScore.parse(event) }.sort_by { |game| [game.start_time, game.id] }
      rescue KeyError, TypeError, NoMethodError => e
        raise SourceChangedError.new("NFL scores aren't shaped as expected: #{e.message}", source: Client::SOURCE)
      end

      # @return [String]
      def inspect
        "#<#{self.class.name}>"
      end
    end
  end
end
