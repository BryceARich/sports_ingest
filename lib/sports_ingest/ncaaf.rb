# frozen_string_literal: true

require_relative "nfl"

module SportsIngest
  # College football (FBS) games from ESPN's public site API. The payloads are the NFL's shape, so games
  # and plays are the NFL's models: {NFL::GameScore}, {NFL::Play} and {NFL::Mark} (ADR 0188).
  module NCAAF
    extend SourceLoader

    load_from "#{__dir__}/ncaaf"

    # FBS games with scores, phase, quarter, clock and game situation, in one request. Games against
    # teams outside FBS are included.
    #
    # @param date [Date, nil] one day's games; +nil+ means the current week as ESPN has it
    # @param client [Client, nil] what ESPN is read through; +nil+ means a new {Client} that keeps
    #   scores fresh for {NFL::Scoreboard::TTL} seconds
    # @return [Array<NFL::GameScore>] sorted by start time
    # @raise [SourceChangedError] if ESPN's payload isn't shaped as expected
    # @raise [HTTPError, ParseError] if the request fails
    # @example
    #   SportsIngest::NCAAF.scores.map { |g| [g.away_team.rank, g.away_team.tri_code, g.home_team.tri_code] }
    def self.scores(date: nil, client: nil)
      Scoreboard.new(client: client).current(date: date)
    end

    # One game's plays, in game order, with the scores and turnovers marked. See {Plays}.
    #
    # @param game_id [String, Integer] ESPN's event ID, {NFL::GameScore#id}
    # @param client [Client, nil] what ESPN is read through; +nil+ means a new {Client} that keeps
    #   plays fresh for {NFL::Plays::TTL} seconds
    # @return [Array<NFL::Play>] empty before the first play
    # @raise [ArgumentError] if +game_id+ isn't digits
    # @raise [SourceChangedError] if ESPN's payload isn't shaped as expected
    # @raise [NotFound, HTTPError, ParseError] if the request fails
    def self.plays(game_id, client: nil)
      Plays.new(client: client).of(game_id)
    end
  end
end
