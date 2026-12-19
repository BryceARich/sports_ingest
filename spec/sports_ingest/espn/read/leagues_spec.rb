# frozen_string_literal: true

require "sports_ingest/espn"

RSpec.describe SportsIngest::ESPN::Read::Leagues do
  subject(:leagues) { described_class.new(game: :football, http: http, configuration: config) }

  # An invented SWID, in the braces-and-GUID form the browser shows.
  let(:swid) { "{11111111-2222-3333-4444-555555555555}" }
  let(:swid_guid) { swid.delete("{}") }
  let(:env) { {"SPORTS_INGEST_ESPN_SWID" => swid} }
  let(:config) { SportsIngest::Configuration.new(env: env).tap { |c| c.raw_cache = :off } }
  let(:limiter) { SportsIngest::HTTP::RateLimiter.new(interval: 0, sleeper: ->(_) {}) }
  let(:http) do
    SportsIngest::HTTP::Client.new(source: :espn, rate_limiter: limiter, max_retries: 0, configuration: config)
  end
  let(:fan_url) do
    "https://fan.api.espn.com/apis/v2/fans/%7B11111111-2222-3333-4444-555555555555%7D?featureFlags=fantasy"
  end
  let(:fan_body) { File.read(File.expand_path("../../../fixtures/espn/fan_leagues.json", __dir__)) }
  let(:settings_body) { File.read(File.expand_path("../../../fixtures/espn/ffl_league_settings.json", __dir__)) }

  before do
    stub_request(:get, fan_url).to_return(status: 200, body: fan_body,
      headers: {"Content-Type" => "application/json"})
    stub_request(:get, %r{/games/ffl/seasons/2026/segments/0/leagues/12345}).to_return(status: 200,
      body: settings_body, headers: {"Content-Type" => "application/json"})
  end

  describe ".new" do
    it "rejects an unknown game" do
      expect { described_class.new(game: :basketball) }.to raise_error(ArgumentError, /game must be one of/)
    end
  end

  describe "#fetch" do
    it "lists the football leagues for the season, with the team count from the settings" do
      expect(leagues.fetch(season: 2026)).to eq(
        [{league_id: 12_345, name: "Invented Football League", size: 3}]
      )
    end

    it "uses the hockey game and season, and skips challenge entries" do
      stub_request(:get, %r{/games/fhl/seasons/2027/segments/0/leagues/67890}).to_return(status: 200,
        body: settings_body, headers: {"Content-Type" => "application/json"})

      hockey = described_class.new(game: :hockey, http: http, configuration: config)
      expect(hockey.fetch(season: 2027).map { |row| row[:league_id] }).to eq([67_890])
    end

    it "returns [] when the account has no leagues in that season" do
      expect(described_class.new(game: :hockey, http: http, configuration: config).fetch(season: 2026)).to eq([])
    end

    it "sends the SWID in the path and featureFlags as a query parameter" do
      leagues.fetch(season: 2026)

      expect(a_request(:get, fan_url)).to have_been_made.once
    end

    it "raises AuthError without the SWID configured, and sends nothing" do
      no_swid = SportsIngest::Configuration.new(env: {}).tap { |c| c.raw_cache = :off }
      unconfigured = described_class.new(game: :football, http: http, configuration: no_swid)

      expect { unconfigured.fetch(season: 2026) }.to raise_error(SportsIngest::AuthError, /SPORTS_INGEST_ESPN_SWID/)
      expect(a_request(:get, /fan\.api\.espn\.com/)).not_to have_been_made
    end

    it "raises AuthError when ESPN rejects the request, and never names the SWID" do
      stub_request(:get, fan_url).to_return(status: 401)

      expect { leagues.fetch(season: 2026) }.to raise_error(SportsIngest::AuthError) { |e|
        expect(e.message).not_to include(swid_guid)
        expect(e.message).not_to include(swid_guid.tr("-", ""))
      }
    end

    it "raises HTTPError with the SWID redacted from the message and the URL" do
      stub_request(:get, fan_url).to_return(status: 500)

      expect { leagues.fetch(season: 2026) }.to raise_error(SportsIngest::HTTPError) { |e|
        expect(e.message).not_to include(swid_guid)
        expect(e.message).not_to include("%7B")
        expect(e.url).to include("<SWID>")
        expect(e.cause).to be_nil
      }
    end

    it "does not leak the SWID from a body that isn't JSON" do
      stub_request(:get, fan_url).to_return(status: 200, body: "{\"id\": \"#{swid_guid}\", oops")

      expect { leagues.fetch(season: 2026) }.to raise_error(SportsIngest::ParseError) { |e|
        expect(e.message).not_to include(swid_guid)
      }
    end

    it "raises SourceChangedError when preferences is missing" do
      stub_request(:get, fan_url).to_return(status: 200, body: "{\"id\": \"x\"}")

      expect { leagues.fetch(season: 2026) }.to raise_error(SportsIngest::SourceChangedError, /preferences/)
    end

    it "rejects a non-positive season" do
      expect { leagues.fetch(season: 0) }.to raise_error(ArgumentError, /season/)
    end
  end
end
