# frozen_string_literal: true

require_relative "../sports_ingest"

module SportsIngest
  # NFL games from ESPN's public site API. Nothing to do with ESPN Fantasy ({ESPN}): no cookies.
  module NFL
    extend SourceLoader

    load_from "#{__dir__}/nfl"

    # The current week's games with scores, phase, quarter, clock and game situation, in one
    # request. See {Scoreboard} for the details.
    #
    # @param client [Client, nil] what ESPN is read through; +nil+ means a new {Client} that keeps
    #   scores fresh for {Scoreboard::TTL} seconds
    # @return [Array<GameScore>] sorted by start time
    # @raise [SourceChangedError] if ESPN's payload isn't shaped as expected
    # @raise [HTTPError, ParseError] if the request fails
    # @example
    #   SportsIngest::NFL.scores.select(&:live?).map { |g| [g.quarter, g.clock, g.possession] }
    def self.scores(client: nil)
      Scoreboard.new(client: client).current
    end

    # One game's plays, in game order, with the scores and turnovers marked. See {Plays}.
    #
    # @param game_id [String, Integer] ESPN's event ID, {GameScore#id}
    # @param client [Client, nil] what ESPN is read through; +nil+ means a new {Client} that keeps
    #   plays fresh for {Plays::TTL} seconds
    # @return [Array<Play>] empty before the first play
    # @raise [ArgumentError] if +game_id+ isn't digits
    # @raise [SourceChangedError] if ESPN's payload isn't shaped as expected
    # @raise [NotFound, HTTPError, ParseError] if the request fails
    # @example
    #   SportsIngest::NFL.plays("401873126").flat_map(&:marks).map(&:kind)
    def self.plays(game_id, client: nil)
      Plays.new(client: client).of(game_id)
    end
  end
end
