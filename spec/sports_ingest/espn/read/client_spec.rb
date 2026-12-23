# frozen_string_literal: true

require "sports_ingest/espn"

RSpec.describe SportsIngest::ESPN::Read::Client do
  subject(:espn) { described_class.new(game: :hockey, http: http, configuration: config) }

  let(:config) { SportsIngest::Configuration.new(env: {}).tap { |c| c.raw_cache = :off } }
  let(:limiter) { SportsIngest::HTTP::RateLimiter.new(interval: 0, sleeper: ->(_) {}) }
  let(:http) do
    SportsIngest::HTTP::Client.new(source: :espn, rate_limiter: limiter, max_retries: 0, configuration: config)
  end
  let(:base) { "https://lm-api-reads.fantasy.espn.com/apis/v3/games/fhl" }
  let(:league_url) { "#{base}/seasons/2027/segments/0/leagues/12345" }
  let(:json) { {"Content-Type" => "application/json;charset=utf-8"} }
  let(:unauthorized) do
    {status: 401, headers: json,
     body: '{"messages":["You are not authorized to view this League."],"details":[{"type":"AUTH_LEAGUE_NOT_VISIBLE"}]}'}
  end

  def with_cookies
    config.espn_s2 = "s2-value"
    config.espn_swid = "{SWID-VALUE}"
  end

  describe ".new" do
    it "maps game names to ESPN's segment" do
      expect(described_class.new(game: :football, http: http).game).to eq("ffl")
      expect(described_class.new(game: "FHL", http: http).game).to eq("fhl")
    end

    it "names the sport of its game, whichever name it was given" do
      sports = %i[hockey fhl football ffl].map { described_class.new(game: it, http: http).sport }

      expect(sports).to eq(%i[hockey hockey football football])
    end

    it "rejects an unknown game" do
      expect { described_class.new(game: :curling) }.to raise_error(ArgumentError, /game must be one of/)
    end

    it "goes through the raw cache by default" do
      stub_request(:get, "#{base}/seasons/2027").to_return(status: 200, headers: json, body: '{"id":2027}')
      config.raw_cache = :memory
      cached = described_class.new(game: :fhl, configuration: config)

      2.times { cached.season(2027) }

      expect(a_request(:get, "#{base}/seasons/2027")).to have_been_made.once
    end
  end

  describe "#url_for" do
    it "adds views as repeated view parameters, in order" do
      expect(espn.url_for("/seasons/2027", %w[mTeam mRoster]))
        .to eq("#{base}/seasons/2027?view=mTeam&view=mRoster")
    end

    it "leaves the query off without views" do
      expect(espn.url_for("seasons/2027")).to eq("#{base}/seasons/2027")
    end
  end

  describe "#league" do
    it "fetches a private league with the cookies" do
      with_cookies
      stub_request(:get, "#{league_url}?view=mSettings")
        .with(headers: {"Cookie" => "espn_s2=s2-value; SWID={SWID-VALUE}"})
        .to_return(status: 200, headers: json, body: '{"id":12345,"settings":{"name":"Spec League"}}')

      league = espn.league(12_345, season: 2027, views: ["mSettings"])

      expect(league.dig("settings", "name")).to eq("Spec League")
    end

    it "raises AuthError naming the missing cookies when a private league is fetched without them" do
      stub_request(:get, "#{league_url}?view=mSettings").to_return(unauthorized)

      expect { espn.league(12_345, season: 2027, views: ["mSettings"]) }
        .to raise_error(SportsIngest::AuthError, /missing: espn_s2, SWID.*SPORTS_INGEST_ESPN_S2/) { |e|
          expect(e.source).to eq(:espn)
        }
      expect(a_request(:get, "#{league_url}?view=mSettings").with { |r| !r.headers.key?("Cookie") })
        .to have_been_made
    end

    it "sends no cookie when only one of the two is set" do
      config.espn_s2 = "s2-value"
      stub_request(:get, league_url).to_return(unauthorized)

      expect { espn.league(12_345, season: 2027) }.to raise_error(SportsIngest::AuthError, /missing: SWID\)/)
      expect(a_request(:get, league_url).with { |r| !r.headers.key?("Cookie") }).to have_been_made
    end

    it "says the cookies may have expired when ESPN rejects them" do
      with_cookies
      stub_request(:get, league_url).to_return(unauthorized)

      expect { espn.league(12_345, season: 2027) }.to raise_error(SportsIngest::AuthError, /may have expired/) { |e|
        expect(e.message).not_to include("s2-value")
      }
    end

    it "raises NotFound for an unknown league" do
      stub_request(:get, league_url).to_return(status: 404, headers: json, body: '{"messages":["Not Found"]}')

      expect { espn.league(12_345, season: 2027) }.to raise_error(SportsIngest::NotFound) { |e|
        expect(e.source).to eq(:espn)
      }
    end

    it "sends the filter as the X-Fantasy-Filter header" do
      stub_request(:get, league_url)
        .with(headers: {"X-Fantasy-Filter" => '{"players":{"limit":5}}'})
        .to_return(status: 200, headers: json, body: "{}")

      expect(espn.league(12_345, season: 2027, filter: {players: {limit: 5}})).to eq({})
    end

    it "rejects IDs that aren't positive Integers" do
      expect { espn.league("12345", season: 2027) }.to raise_error(ArgumentError, /league_id/)
      expect { espn.league(12_345, season: 0) }.to raise_error(ArgumentError, /season/)
    end
  end

  describe "#league_or_history" do
    # Invented league; ESPN's shapes as checked live on 2026-12-20 (ADR 0137).
    let(:past_url) { "#{base}/seasons/2017/segments/0/leagues/12345?view=mTeam" }
    let(:history_url) { "#{base}/leagueHistory/12345" }
    let(:history_query) { {"view" => "mTeam", "seasonId" => "2017"} }
    let(:not_found) { {status: 404, headers: json, body: '{"messages":["Not Found"]}'} }
    let(:entry) { {"id" => 12_345, "seasonId" => 2017, "teams" => [{"id" => 1}]} }

    def stub_history(response)
      stub_request(:get, history_url).with(query: history_query).to_return(response)
    end

    it "reads the league endpoint when it has the season, without asking leagueHistory" do
      stub_request(:get, "#{league_url}?view=mTeam")
        .to_return(status: 200, headers: json, body: '{"id":12345,"seasonId":2027}')

      payload, response = espn.league_or_history(12_345, season: 2027, views: ["mTeam"])

      expect(payload).to include("seasonId" => 2027)
      expect(response.fetched_at).to be_a(Time)
      expect(a_request(:get, /leagueHistory/)).not_to have_been_made
    end

    it "falls back to leagueHistory when the league endpoint has no such season" do
      stub_request(:get, past_url).to_return(not_found)
      stub_history(status: 200, headers: json, body: [entry].to_json)

      payload, response = espn.league_or_history(12_345, season: 2017, views: ["mTeam"])

      expect(payload).to eq(entry)
      expect(response.url).to include("leagueHistory")
    end

    it "falls back to leagueHistory when the league endpoint refuses the season" do
      stub_request(:get, past_url).to_return(unauthorized)
      stub_history(status: 200, headers: json, body: [entry].to_json)

      expect(espn.league_or_history(12_345, season: 2017, views: ["mTeam"]).first).to eq(entry)
    end

    it "takes the entry for the season asked for" do
      stub_request(:get, past_url).to_return(not_found)
      stub_history(status: 200, headers: json, body: [entry.merge("seasonId" => 2016), entry].to_json)

      expect(espn.league_or_history(12_345, season: 2017, views: ["mTeam"]).first["seasonId"]).to eq(2017)
    end

    it "raises NotFound naming the league, game and season when neither endpoint has it" do
      stub_request(:get, past_url).to_return(not_found)
      stub_history(not_found)

      expect { espn.league_or_history(12_345, season: 2017, views: ["mTeam"]) }
        .to raise_error(SportsIngest::NotFound, /ESPN hockey league 12345 has no season 2017/) { |e|
          expect(e.source).to eq(:espn)
        }
    end

    it "raises NotFound when leagueHistory has no entry for the season" do
      stub_request(:get, past_url).to_return(not_found)
      stub_history(status: 200, headers: json, body: "[]")

      expect { espn.league_or_history(12_345, season: 2017, views: ["mTeam"]) }
        .to raise_error(SportsIngest::NotFound, /has no season 2017/)
    end

    it "names football in the NotFound message for a football client" do
      football = described_class.new(game: :football, http: http, configuration: config)
      football_base = "https://lm-api-reads.fantasy.espn.com/apis/v3/games/ffl"
      stub_request(:get, "#{football_base}/seasons/2017/segments/0/leagues/12345?view=mTeam").to_return(not_found)
      stub_request(:get, "#{football_base}/leagueHistory/12345").with(query: history_query).to_return(not_found)

      expect { football.league_or_history(12_345, season: 2017, views: ["mTeam"]) }
        .to raise_error(SportsIngest::NotFound, /ESPN football league 12345 has no season 2017/)
    end

    it "raises the league endpoint's AuthError when leagueHistory doesn't have the season either" do
      with_cookies
      stub_request(:get, past_url).to_return(unauthorized)
      stub_history(not_found)

      expect { espn.league_or_history(12_345, season: 2017, views: ["mTeam"]) }
        .to raise_error(SportsIngest::AuthError, /rejected the espn_s2/) { |e|
          expect(e.message).not_to include("s2-value", "SWID-VALUE")
        }
    end

    it "raises leagueHistory's AuthError, as the season may be there behind the cookies" do
      stub_request(:get, past_url).to_return(not_found)
      stub_history(unauthorized)

      expect { espn.league_or_history(12_345, season: 2017, views: ["mTeam"]) }
        .to raise_error(SportsIngest::AuthError, /missing: espn_s2, SWID/)
    end

    it "raises SourceChangedError when leagueHistory isn't an array" do
      stub_request(:get, past_url).to_return(not_found)
      stub_history(status: 200, headers: json, body: entry.to_json)

      expect { espn.league_or_history(12_345, season: 2017, views: ["mTeam"]) }
        .to raise_error(SportsIngest::SourceChangedError, /should be a JSON array/)
    end

    it "keeps the cookies out of a NotFound message" do
      with_cookies
      stub_request(:get, past_url).to_return(not_found)
      stub_history(not_found)

      expect { espn.league_or_history(12_345, season: 2017, views: ["mTeam"]) }
        .to raise_error(SportsIngest::NotFound) { |e| expect(e.message).not_to include("s2-value", "SWID-VALUE") }
    end

    it "rejects a league or season that isn't a positive Integer" do
      expect { espn.league_or_history("12345", season: 2017) }.to raise_error(ArgumentError, /league_id/)
      expect { espn.league_or_history(12_345, season: 0) }.to raise_error(ArgumentError, /season/)
    end
  end

  describe "#get_json" do
    it "raises ParseError for a body that isn't JSON" do
      stub_request(:get, "#{base}/seasons/2027").to_return(status: 200, body: "<html>sign in</html>")

      expect { espn.season(2027) }.to raise_error(SportsIngest::ParseError, /isn't JSON/)
    end

    it "passes extra query parameters through" do
      stub_request(:get, "#{base}/seasons/2027/players?view=kona_player_info&scoringPeriodId=3")
        .to_return(status: 200, headers: json, body: "[]")

      expect(espn.get_json("seasons/2027/players", views: ["kona_player_info"], params: {scoringPeriodId: 3}))
        .to eq([])
    end
  end

  describe "#inspect" do
    it "never shows the cookies" do
      with_cookies

      expect(espn.inspect).to include("[REDACTED]")
      expect(espn.inspect).not_to match(/s2-value|SWID-VALUE/)
    end
  end

  it "fetches season metadata", vcr: {cassette_name: "espn/fhl_season_2027"} do
    live = described_class.new(game: :hockey, http: http)

    expect(live.season(2027)).to include("id" => 2027, "gameId" => 4, "currentScoringPeriod" => a_kind_of(Hash))
  end
end
