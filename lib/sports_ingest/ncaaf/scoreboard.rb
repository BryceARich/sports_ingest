# frozen_string_literal: true

module SportsIngest
  module NCAAF
    # FBS games from one request to +/scoreboard+.
    class Scoreboard < NFL::Scoreboard
      # ESPN's group for FBS. Without it the response holds other divisions' games.
      FBS_GROUP = 80

      # More games than an FBS week has.
      LIMIT = 500

      # @param client [Client, nil] what ESPN is read through; +nil+ means a new {Client} with a
      #   {NFL::Scoreboard::TTL}-second raw-cache TTL
      def initialize(client: nil)
        super(client: client || Client.new(ttl: TTL))
      end

      # @param date [Date, nil] one day's games; +nil+ means the current week as ESPN has it
      # @return [Array<NFL::GameScore>] sorted by start time; empty when ESPN lists none
      # @raise [ArgumentError] if +date+ isn't a date
      # @raise [SourceChangedError] if the payload isn't shaped as expected, or no game in it can be read
      # @raise [HTTPError, ParseError] as {NFL::Client#get_json} does
      def current(date: nil)
        raise ArgumentError, "date must be a Date, got #{date.inspect}" unless date.nil? || date.respond_to?(:strftime)

        day = date && "&dates=#{date.strftime("%Y%m%d")}"
        games(@client.get_json("scoreboard?groups=#{FBS_GROUP}&limit=#{LIMIT}#{day}"))
      end

      private

      def league
        :ncaaf
      end

      # A college day holds many small schools, so one game ESPN gives too little for is left out, with a
      # warning, rather than losing the day. If none can be read, the first error is raised.
      def games(payload)
        events = payload.fetch("events")
        raise TypeError, "events is a #{events.class}, not an Array" unless events.is_a?(Array)

        errors = []
        games = events.filter_map do |event|
          NFL::GameScore.parse(event, league: league)
        rescue SourceChangedError => e
          errors << e
          nil
        end
        raise errors.first if games.empty? && !errors.empty?

        errors.each { |error| Kernel.warn("sports_ingest: skipped a game: #{error.message}") }
        games.sort_by { |game| [game.start_time, game.id] }
      rescue KeyError, TypeError, NoMethodError => e
        raise SourceChangedError.new("NCAAF scores aren't shaped as expected: #{e.message}", source: league)
      end
    end
  end
end
