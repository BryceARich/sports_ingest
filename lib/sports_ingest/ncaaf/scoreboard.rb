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
      # @raise [SourceChangedError] if the payload isn't shaped as expected
      # @raise [HTTPError, ParseError] as {NFL::Client#get_json} does
      def current(date: nil)
        day = date && "&dates=#{date.strftime("%Y%m%d")}"
        games(@client.get_json("scoreboard?groups=#{FBS_GROUP}&limit=#{LIMIT}#{day}"))
      end

      private

      def league
        :ncaaf
      end
    end
  end
end
