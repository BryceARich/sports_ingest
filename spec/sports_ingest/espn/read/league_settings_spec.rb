# frozen_string_literal: true

require "sports_ingest/espn"

RSpec.describe SportsIngest::ESPN::Read::LeagueSettings do
  subject(:league_settings) { described_class.new(client: client) }

  let(:config) { SportsIngest::Configuration.new(env: {}).tap { |c| c.raw_cache = :off } }
  let(:limiter) { SportsIngest::HTTP::RateLimiter.new(interval: 0, sleeper: ->(_) {}) }
  let(:http) do
    SportsIngest::HTTP::Client.new(source: :espn, rate_limiter: limiter, max_retries: 0, configuration: config)
  end
  let(:client) { SportsIngest::ESPN::Read::Client.new(game: :football, http: http, configuration: config) }
  let(:url) do
    "https://lm-api-reads.fantasy.espn.com/apis/v3/games/ffl/seasons/2026/segments/0/leagues/12345" \
      "?view=mSettings&view=mTeam"
  end
  # ESPN's default PPR league settings (public league defaults, 2026), with invented teams.
  let(:body) { File.read(File.expand_path("../../../fixtures/espn/ffl_league_settings.json", __dir__)) }
  let(:payload) { JSON.parse(body) }

  describe ".new" do
    it "builds a client for the game" do
      expect(described_class.new(game: :hockey).client.game).to eq("fhl")
    end

    it "needs a game or a client" do
      expect { described_class.new }.to raise_error(ArgumentError, /game: or client:/)
    end
  end

  describe "the draft" do
    # ESPN's public default football draft settings (10 teams, no date), captured 2027-01-02.
    let(:captured) { JSON.parse(File.read(File.expand_path("../../../fixtures/espn/ffl_default_draft_settings.json", __dir__))) }
    let(:team_ids) { payload["teams"].map { it["id"] } }

    def draft_of(settings)
      payload["settings"]["draftSettings"] = settings
      league_settings.parse(payload).slice(:draft_order, :draft_order_type, :draft_time)
    end

    it "carries the order when it names every team once" do
      order = team_ids.reverse

      expect(draft_of(captured.merge("pickOrder" => order, "date" => 1_788_134_400_000)))
        .to eq(draft_order: order, draft_order_type: "DRAFT_START", draft_time: Time.utc(2026, 8, 31, 0, 0))
    end

    it "is nil when ESPN has no draft settings" do
      expect(draft_of(nil)).to eq(draft_order: nil, draft_order_type: nil, draft_time: nil)
    end

    it "is nil when the order doesn't match the teams" do
      expect(draft_of(captured)[:draft_order]).to be_nil
      expect(draft_of(captured.merge("pickOrder" => team_ids + team_ids.take(1)))[:draft_order]).to be_nil
    end

    it "raises when ESPN sends a field as another type" do
      {"pickOrder" => "1,2,3", "orderType" => 3, "date" => "2026-08-31"}.each do |key, value|
        expect { draft_of(captured.merge(key => value)) }.to raise_error(SportsIngest::SourceChangedError)
      end
      expect { draft_of(captured.merge("pickOrder" => ["1", "2"])) }.to raise_error(SportsIngest::SourceChangedError, /pickOrder/)
    end

    it "raises when draftSettings isn't an object" do
      expect { draft_of([1]) }.to raise_error(SportsIngest::SourceChangedError, /draftSettings/)
    end
  end

  describe "#fetch" do
    before do
      stub_request(:get, url).to_return(status: 200, body: body,
        headers: {"Content-Type" => "application/json"})
    end

    it "asks for the mSettings and mTeam views" do
      league_settings.fetch(12_345, season: 2026)

      expect(a_request(:get, url)).to have_been_made.once
    end

    it "returns the league's identity" do
      expect(league_settings.fetch(12_345, season: 2026))
        .to include(league_id: 12_345, season: 2026, game: "ffl", name: "Invented Test League", size: 3,
          scoring_type: "H2H_POINTS")
    end

    it "maps stat IDs to points" do
      scoring = league_settings.fetch(12_345, season: 2026)[:scoring]

      expect(scoring).to include(3 => 0.04, 4 => 4.0, 20 => -2.0, 24 => 0.1, 53 => 1.0, 72 => -2.0, 85 => -1.0)
      expect(scoring.keys).to all(be_an(Integer))
      expect(scoring.values).to all(be_a(Float))
    end

    it "matches ESPN's PPR defaults when named through StatIds" do
      scoring = league_settings.fetch(12_345, season: 2026)[:scoring]
      named = scoring.to_h { |id, points| [SportsIngest::ESPN::Read::StatIds.abbrev(:football, id), points] }

      expect(named).to include("PY" => 0.04, "PTD" => 4.0, "INT" => -2.0, "RY" => 0.1, "RTD" => 6.0,
        "REY" => 0.1, "RETD" => 6.0, "REC" => 1.0, "FUML" => -2.0, "FG0" => 3.0, "FG40" => 4.0,
        "FG50" => 5.0, "FG60" => 6.0, "FGM" => -1.0, "PAT" => 1.0)
      expect(scoring.keys.map { |id| SportsIngest::ESPN::Read::StatIds.abbrev(:football, id) }).to all(be_a(String))
    end

    it "keeps per-slot points, such as D/ST points-allowed tiers" do
      settings = league_settings.fetch(12_345, season: 2026)

      expect(settings[:scoring_by_slot].keys).to eq(["D/ST"])
      expect(settings[:scoring_by_slot]["D/ST"]).to include(89 => 5.0, 92 => 1.0, 125 => -5.0, 136 => -7.0)
      expect(settings[:scoring][89]).to eq(0.0)
    end

    it "lists the roster slots that have a count" do
      expect(league_settings.fetch(12_345, season: 2026)[:roster_slots])
        .to eq("QB" => 1, "RB" => 2, "WR" => 2, "TE" => 1, "D/ST" => 1, "K" => 1, "BE" => 7, "IR" => 1, "FLEX" => 1)
    end

    it "names the positions with a roster limit, by position ID, leaving out -1 and unused position 0" do
      expect(league_settings.fetch(12_345, season: 2026)[:position_limits])
        .to eq("QB" => 4, "RB" => 8, "WR" => 8, "TE" => 3, "K" => 3, "D/ST" => 3)
    end

    it "lists teams with owners' display names and no member IDs" do
      settings = league_settings.fetch(12_345, season: 2026)

      expect(settings[:teams]).to eq([
        {id: 1, abbrev: "PUCK", name: "Pucks and Pigskins", owners: ["pucksandpigskins"]},
        {id: 2, abbrev: "GUS", name: "Gridiron Gus", owners: %w[gridirongus waiverwendy]},
        {id: 3, abbrev: "WW", name: "Waiver Wire Wonders", owners: []}
      ])
      expect(settings.to_s).not_to include("AAAA")
    end
  end

  describe "#fetch for a past season" do
    let(:base) { "https://lm-api-reads.fantasy.espn.com/apis/v3/games/ffl" }
    let(:history_url) { "#{base}/leagueHistory/12345" }
    let(:history_query) { "view=mSettings&view=mTeam&seasonId=2017" }
    let(:not_found) { {status: 404, headers: {"Content-Type" => "application/json"}, body: "{}"} }

    before do
      stub_request(:get, "#{base}/seasons/2017/segments/0/leagues/12345?view=mSettings&view=mTeam")
        .to_return(not_found)
    end

    it "reads the season from leagueHistory, in the same shape as the league endpoint gives" do
      stub_request(:get, history_url).with(query: history_query)
        .to_return(status: 200, headers: {"Content-Type" => "application/json"},
          body: [payload.merge("seasonId" => 2017)].to_json)

      settings = league_settings.fetch(12_345, season: 2017)

      expect(settings).to eq(league_settings.parse(payload).merge(season: 2017))
    end

    it "raises NotFound when the league didn't play that season" do
      stub_request(:get, history_url).with(query: history_query).to_return(not_found)

      expect { league_settings.fetch(12_345, season: 2017) }
        .to raise_error(SportsIngest::NotFound, /football league 12345 has no season 2017/)
    end
  end

  describe "#parse" do
    let(:hockey) do
      described_class.new(client: SportsIngest::ESPN::Read::Client.new(game: :hockey, http: http, configuration: config))
    end
    let(:category_league) do
      {
        "id" => 7, "seasonId" => 2027,
        "settings" => {
          "name" => "Cats", "size" => 0,
          "rosterSettings" => {"lineupSlotCounts" => {"3" => 9, "4" => 5, "5" => 2, "6" => 1, "7" => 5, "8" => 1,
                                                      "0" => 0, "9" => 2},
                               "positionLimits" => {"1" => -1, "4" => 0, "5" => 4, "8" => 2}},
          "scoringSettings" => {
            "scoringType" => "H2H_CATEGORY",
            "scoringItems" => [
              {"statId" => 13, "points" => 1.0, "isReverseItem" => false, "pointsOverrides" => {}},
              {"statId" => 10, "points" => 1.0, "isReverseItem" => true}
            ]
          }
        },
        "teams" => []
      }
    end

    it "reads a hockey category league, with reverse stats and unknown slots" do
      settings = hockey.parse(category_league)

      expect(settings).to include(game: "fhl", scoring_type: "H2H_CATEGORY", scoring: {13 => 1.0, 10 => 1.0},
        scoring_by_slot: {}, reverse_stat_ids: [10], teams: [])
      expect(settings[:roster_slots])
        .to eq("F" => 9, "D" => 5, "G" => 2, "UTIL" => 1, "BE" => 5, "IR" => 1, "slot_9" => 2)
      expect(settings[:position_limits]).to eq("D" => 0, "G" => 4, "position_8" => 2)
    end

    it "has no position limits when ESPN sends none" do
      payload["settings"]["rosterSettings"].delete("positionLimits")

      expect(league_settings.parse(payload)[:position_limits]).to eq({})
    end

    it "raises SourceChangedError for a non-integer position ID" do
      payload["settings"]["rosterSettings"]["positionLimits"] = {"QB" => 2}

      expect { league_settings.parse(payload) }
        .to raise_error(SportsIngest::SourceChangedError, /position ID should be an integer/)
    end

    it "raises SourceChangedError when settings are missing" do
      expect { league_settings.parse(payload.except("settings")) }
        .to raise_error(SportsIngest::SourceChangedError, /no "settings" object/)
    end

    it "raises SourceChangedError for a scoring item without a stat ID" do
      payload["settings"]["scoringSettings"]["scoringItems"] << {"points" => 1.0}

      expect { league_settings.parse(payload) }
        .to raise_error(SportsIngest::SourceChangedError, /Integer statId/)
    end

    it "raises SourceChangedError for non-numeric points" do
      payload["settings"]["scoringSettings"]["scoringItems"].first["points"] = "2"

      expect { league_settings.parse(payload) }.to raise_error(SportsIngest::SourceChangedError, /points/)
    end

    it "raises SourceChangedError for a payload that isn't an object" do
      expect { league_settings.parse([]) }.to raise_error(SportsIngest::SourceChangedError, /JSON object/)
    end
  end

  it "keeps inspect short" do
    expect(league_settings.inspect).to eq('#<SportsIngest::ESPN::Read::LeagueSettings game="ffl">')
  end
end
