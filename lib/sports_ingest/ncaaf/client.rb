# frozen_string_literal: true

module SportsIngest
  module NCAAF
    # {NFL::Client} for college football's paths, cached under +:ncaaf+.
    class Client < NFL::Client
      # Base URL of the site API.
      BASE_URL = "https://site.api.espn.com/apis/site/v2/sports/football/college-football"

      # The source recorded on errors and used for the cache TTL.
      SOURCE = :ncaaf
    end
  end
end
