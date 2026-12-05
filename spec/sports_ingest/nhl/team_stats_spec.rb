# frozen_string_literal: true

require "sports_ingest/nhl"

# In-game team stats from the game center's right rail (M2-13, ADR 0123). Recorded on 2026-12-04:
# SEA at ANA (2026020463) in the third period, the finished CBJ at NJD (2026020378), and a game
# that hadn't started (2026020464).
RSpec.describe SportsIngest::NHL::TeamStats do
  subject(:team_stats) { described_class.new(client: client) }

  let(:config) { SportsIngest::Configuration.new(env: {}).tap { |c| c.raw_cache = :off } }
  let(:http) do
    SportsIngest::HTTP::Client.new(source: :nhl, max_retries: 0, configuration: config,
      rate_limiter: SportsIngest::HTTP::RateLimiter.new(interval: 0, sleeper: ->(_) {}))
  end
  let(:client) { SportsIngest::NHL::Client.new(http: http) }

  describe "a live game", vcr: {cassette_name: "nhl/right_rail_2026020463_live"} do
    it "reads both sides' stats while the game is in progress" do
      live = SportsIngest::NHL.scores(date: "2026-12-04", client: client).find { |score| score.id == "2026020463" }
      stats = SportsIngest::NHL.team_stats(2026020463, client: client)

      expect(live).to be_live
      expect(stats).to be_reported
      expect(stats.game_id).to eq(live.id)
      expect(stats.home).to have_attributes(shots: 27, hits: 24, blocked_shots: 6, faceoffs_won: 24,
        faceoffs_taken: 52, faceoff_pct: 0.461538, giveaways: 7, takeaways: 3, penalty_minutes: 6,
        power_play: SportsIngest::NHL::PowerPlay.new(goals: 1, opportunities: 2))
      expect(stats.away).to have_attributes(shots: 16, hits: 19, blocked_shots: 24, faceoffs_won: 28,
        faceoffs_taken: 52, faceoff_pct: 0.538462, giveaways: 14, takeaways: 2, penalty_minutes: 4)
      expect(stats.away.power_play.to_s).to eq("0/3")
    end
  end

  describe "a finished game", vcr: {cassette_name: "nhl/right_rail_2026020378"} do
    it "reads the final stats, a real zero included" do
      stats = team_stats.fetch("2026020378")

      expect(stats.home).to have_attributes(shots: 30, hits: 17, blocked_shots: 15, faceoffs_won: 23,
        takeaways: 0, penalty_minutes: 4)
      expect(stats.away).to have_attributes(shots: 21, hits: 16, faceoff_pct: 0.488889)
      expect(stats.home.power_play).to have_attributes(goals: 0, opportunities: 3)
    end

    it "round-trips through JSON" do
      stats = team_stats.fetch(2026020378)

      expect(SportsIngest::NHL::GameStats.from_h(JSON.parse(stats.to_json))).to eq(stats)
    end
  end

  describe "a game not yet started", vcr: {cassette_name: "nhl/right_rail_2026020464_pregame"} do
    it "has nil for every stat on both sides" do
      stats = team_stats.fetch(2026020464)

      expect(stats).not_to be_reported
      expect(stats.home.to_h.values).to all(be_nil)
      expect(stats.away).to eq(SportsIngest::NHL::TeamGameStats.new)
      expect(SportsIngest::NHL::GameStats.from_h(JSON.parse(stats.to_json))).to eq(stats)
    end
  end

  describe "errors" do
    def row(category, away, home) = {"category" => category, "awayValue" => away, "homeValue" => home}

    def payload(overrides = {})
      values = {"sog" => 1, "faceoffWinningPctg" => 0.5, "faceoffWins" => "1/2", "powerPlay" => "0/1",
                "pim" => 2, "hits" => 3, "blockedShots" => 4, "giveaways" => 5, "takeaways" => 6}.merge(overrides)
      {"gameInfo" => {}, "teamGameStats" => values.map { |category, value| row(category, value, value) }}
    end

    def parse(payload) = described_class.parse(payload, game_id: 2026020001)

    it "ignores categories it doesn't read" do
      expect(parse(payload("somethingNew" => 9)).home.hits).to eq(3)
    end

    it "treats an empty block like a missing one" do
      expect(parse({"gameInfo" => {}, "teamGameStats" => []})).not_to be_reported
    end

    it "raises SourceChangedError when a category it reads is missing" do
      broken = payload
      broken["teamGameStats"].reject! { |r| r["category"] == "hits" }

      expect { parse(broken) }.to raise_error(SportsIngest::SourceChangedError, /hits/)
    end

    it "raises SourceChangedError for a value of the wrong shape" do
      [{"hits" => "3"}, {"hits" => nil}, {"powerPlay" => 1}, {"faceoffWins" => "22"},
        {"faceoffWinningPctg" => "50%"}].each do |bad|
        expect { parse(payload(bad)) }.to raise_error(SportsIngest::SourceChangedError), bad.inspect
      end
    end

    it "raises SourceChangedError for a payload that isn't a right rail" do
      [{}, {"gameInfo" => {}, "teamGameStats" => {}}, []].each do |bad|
        expect { parse(bad) }.to raise_error(SportsIngest::SourceChangedError), bad.inspect
      end
    end

    it "refuses a game ID that isn't all digits without asking the NHL" do
      expect { team_stats.fetch("../score") }.to raise_error(ArgumentError, /game_id/)
    end

    it "raises NotFound for a game the NHL doesn't have" do
      stub_request(:get, "https://api-web.nhle.com/v1/gamecenter/2026029999/right-rail").to_return(status: 404)

      expect { team_stats.fetch(2026029999) }.to raise_error(SportsIngest::NotFound)
    end

    it "validates the models" do
      expect { SportsIngest::NHL::TeamGameStats.new(hits: -1) }.to raise_error(ArgumentError, /hits/)
      expect { SportsIngest::NHL::TeamGameStats.new(faceoff_pct: 48.3) }.to raise_error(ArgumentError, /faceoff_pct/)
      expect { SportsIngest::NHL::TeamGameStats.new(corsi: 1) }.to raise_error(ArgumentError, /corsi/)
      expect { SportsIngest::NHL::PowerPlay.new(goals: nil, opportunities: 1) }.to raise_error(ArgumentError, /goals/)
    end
  end
end
