# frozen_string_literal: true

require "json"
require "sports_ingest/nfl"

# Offline. +scoreboard.json+ is two games of real scoreboards from 2026-12-23 and
# +live_scoreboard.json+ is reads of a live game (see spec/fixtures/nfl/README.md), both trimmed.
# Cases the capture didn't hit are built here from ESPN's field names.
RSpec.describe SportsIngest::NFL::Scoreboard do
  subject(:scoreboard) { described_class.new(client: client) }

  let(:config) { SportsIngest::Configuration.new(env: {}).tap { |c| c.raw_cache = :off } }
  let(:client) { SportsIngest::NFL::Client.new(http: http) }
  let(:http) do
    SportsIngest::HTTP::Client.new(source: :nfl, max_retries: 0, configuration: config,
      rate_limiter: SportsIngest::HTTP::RateLimiter.new(interval: 0, sleeper: ->(_) {}))
  end
  let(:url) { "#{SportsIngest::NFL::Client::BASE_URL}/scoreboard" }
  let(:fixture) { File.read(File.expand_path("../../fixtures/nfl/scoreboard.json", __dir__), encoding: "UTF-8") }

  def stub_scoreboard(body)
    body = JSON.generate(body) unless body.is_a?(String)
    stub_request(:get, url).to_return(status: 200, headers: {"Content-Type" => "application/json"}, body: body)
  end

  # Home DAL (ID 6) against away PHI (ID 21).
  def event(name: "STATUS_IN_PROGRESS", state: "in", completed: false, period: 2, clock: 754.0, situation: nil)
    competition = {"competitors" => [
      {"homeAway" => "home", "score" => "14", "team" => {"id" => "6", "abbreviation" => "DAL"}},
      {"homeAway" => "away", "score" => "10", "team" => {"id" => "21", "abbreviation" => "PHI"}}
    ]}
    competition["situation"] = situation if situation
    {"id" => "1", "date" => "2026-12-25T01:15Z", "competitions" => [competition],
     "status" => {"clock" => clock, "period" => period,
                  "type" => {"name" => name, "state" => state, "completed" => completed}}}
  end

  def read(**fields)
    stub_scoreboard("events" => [event(**fields)])
    scoreboard.current.first
  end

  def situation(**overrides)
    {"possession" => "6", "down" => 2, "distance" => 7, "yardLine" => 88, "isRedZone" => true,
     "downDistanceText" => "2nd & 7 at PHI 12",
     "homeTimeouts" => 3, "awayTimeouts" => 1}.merge(overrides.transform_keys(&:to_s))
  end

  describe "the recorded scoreboard" do
    before { stub_scoreboard(fixture) }

    let(:games) { scoreboard.current }

    it "reads a finished overtime tie and a scheduled game, by start time" do
      tie, upcoming = games

      expect(tie).to have_attributes(phase: :final, quarter: 5, final?: true, live?: false, possession: nil)
      expect([tie.home_team.score, tie.away_team.score]).to eq([13, 13])
      expect(upcoming).to have_attributes(phase: :pre, quarter: nil, clock: nil, seconds_remaining: nil,
        possession: nil, down: nil, red_zone: nil)
      expect(upcoming.home_team).to have_attributes(score: nil, timeouts: nil)
      expect(upcoming.start_time).to be_utc
    end

    it "looks teams up as football teams" do
      dallas = games.flat_map { |g| [g.home_team, g.away_team] }.find { |side| side.tri_code == "DAL" }

      expect(dallas.team.name).to eq("Dallas Cowboys")
    end

    it "round-trips through the processed cache" do
      cache = SportsIngest::Cache::Processed.new(store: SportsIngest::Cache::MemoryStore.new)
      cache.write("nfl/scores", games, source: :nfl)

      expect(cache.read("nfl/scores", model: SportsIngest::NFL::GameScore).models).to eq(games)
    end
  end

  describe "a recorded live game" do
    let(:recorded) do
      JSON.parse(File.read(File.expand_path("../../fixtures/nfl/live_scoreboard.json", __dir__), encoding: "UTF-8"))
    end

    def game(name)
      stub_scoreboard("events" => [recorded.fetch(name)])
      scoreboard.current.first
    end

    def timeouts(score) = [score.home_team.timeouts, score.away_team.timeouts]

    def points(score) = [score.home_team.score, score.away_team.score]

    {"scheduled" => :pre, "in_play" => :in_progress, "end_of_period" => :end_of_quarter,
     "halftime" => :halftime, "final" => :final, "final_overtime" => :final,
     "overtime_hand_made" => :overtime}.each do |name, phase|
      it "reads #{name} as #{phase}" do
        expect(game(name).phase).to eq(phase)
      end
    end

    it "reads a down in play, measuring the spot from the home goal line" do
      expect(game("in_play")).to have_attributes(possession: :home, down: 2, distance: 8, yard_line: 23,
        yards_to_endzone: 77, red_zone: false)
    end

    it "reads a red zone drive by the away side" do
      expect(game("red_zone")).to have_attributes(possession: :away, down: 1, distance: 10,
        yards_to_endzone: 16, red_zone: true)
    end

    it "has a spot but no possession on a kickoff" do
      expect(game("opening_kickoff")).to have_attributes(possession: nil, down: 1, yard_line: 21,
        yards_to_endzone: nil)
    end

    it "counts a used timeout" do
      expect(timeouts(game("team_timeout"))).to eq([2, 3])
    end

    %w[after_touchdown after_extra_point].each do |name|
      it "has no down, spot or red zone #{name.tr("_", " ")}, but keeps timeouts" do
        score = game(name)

        expect(score).to have_attributes(possession: nil, down: nil, distance: nil, yard_line: nil,
          yards_to_endzone: nil, red_zone: nil)
        expect(timeouts(score)).to eq([3, 3])
      end
    end

    it "has no situation at halftime, not even timeouts" do
      score = game("halftime")

      expect(score).to have_attributes(down: nil, yard_line: nil, red_zone: nil)
      expect(timeouts(score)).to eq([nil, nil])
    end

    it "reports a score that drops and comes back, as ESPN did" do
      reads = %w[score_before_drop score_dropped score_restored].map { |name| points(game(name)) }

      expect(reads).to eq([[7, 10], [7, 7], [7, 10]])
    end
  end

  describe "phases" do
    [
      ["before the game", {name: "STATUS_SCHEDULED", state: "pre", period: 0, clock: 0.0}, :pre],
      ["in play", {}, :in_progress],
      ["at the end of a quarter", {name: "STATUS_END_PERIOD", period: 1, clock: 0.0}, :end_of_quarter],
      ["at halftime", {name: "STATUS_HALFTIME", clock: 0.0}, :halftime],
      ["in overtime", {period: 5}, :overtime],
      ["when final", {name: "STATUS_FINAL", state: "post", completed: true, period: 4, clock: 0.0}, :final],
      ["when postponed", {name: "STATUS_POSTPONED", state: "post", period: 0, clock: 0.0}, :unknown]
    ].each do |description, fields, phase|
      it "is #{phase} #{description}" do
        expect(read(**fields).phase).to eq(phase)
      end
    end

    it "keeps a game live under a status it doesn't know, and warns once" do
      SportsIngest::NFL::GameScore::WARNED.clear
      stub_scoreboard("events" => [event(name: "STATUS_WARP"), event(name: "STATUS_WARP")])

      games = nil
      expect { games = scoreboard.current }.to output(/\A[^\n]*unknown status "STATUS_WARP"[^\n]*\n\z/).to_stderr
      expect(games.map(&:phase)).to eq(%i[in_progress in_progress])
    end
  end

  describe "the situation" do
    it "reads a red zone drive" do
      game = read(situation: situation)

      expect(game).to have_attributes(possession: :home, down: 2, distance: 7, yard_line: 88, yards_to_endzone: 12,
        red_zone: true, quarter: 2, clock: "12:34")
      expect([game.home_team.timeouts, game.away_team.timeouts]).to eq([3, 1])
    end

    it "counts the away side's yards toward the home goal line" do
      expect(read(situation: situation(possession: "21", yardLine: 8))).to have_attributes(possession: :away,
        yards_to_endzone: 8)
    end

    it "is all nil for a live game with none" do
      game = read

      expect(game).to have_attributes(possession: nil, down: nil, distance: nil, yard_line: nil,
        yards_to_endzone: nil, red_zone: nil)
      expect(game.home_team.timeouts).to be_nil
    end

    it "drops the placeholders ESPN sends between plays" do
      game = read(situation: situation(down: -1, distance: -1))

      expect(game).to have_attributes(possession: nil, down: nil, distance: nil, yard_line: nil,
        yards_to_endzone: nil, red_zone: nil)
      expect([game.home_team.timeouts, game.away_team.timeouts]).to eq([3, 1])
    end

    it "keeps a distance of 0 on a real down" do
      game = read(situation: situation(down: 4, distance: 0, downDistanceText: "4th & 0 at PHI 12"))

      expect(game).to have_attributes(down: 4, distance: 0)
    end

    ["", "  "].each do |text|
      it "has no down or spot when downDistanceText is #{text.inspect}" do
        game = read(situation: situation(downDistanceText: text))

        expect(game).to have_attributes(possession: nil, down: nil, distance: nil, yard_line: nil,
          yards_to_endzone: nil, red_zone: nil)
        expect([game.home_team.timeouts, game.away_team.timeouts]).to eq([3, 1])
      end
    end

    it "reads out-of-range timeouts as nil" do
      game = read(situation: situation(homeTimeouts: -1, awayTimeouts: -1))

      expect([game.home_team.timeouts, game.away_team.timeouts]).to eq([nil, nil])
    end

    it "reads a quarter of 0 as nil" do
      expect(read(period: 0).quarter).to be_nil
      expect(read(name: "STATUS_CANCELED", state: "post", completed: true, period: 0).quarter).to be_nil
    end

    it "is ignored once the game isn't live" do
      game = read(name: "STATUS_FINAL", state: "post", completed: true, situation: situation)

      expect(game).to have_attributes(possession: nil, down: nil, red_zone: nil)
    end
  end

  describe "changed payloads" do
    def expect_changed(body)
      stub_scoreboard(body)

      expect { scoreboard.current }.to raise_error(SportsIngest::SourceChangedError) { |e| expect(e.source).to eq(:nfl) }
    end

    it "raises without an events list" do
      expect_changed({})
    end

    it "raises without a competitor's team" do
      changed = event
      changed["competitions"][0]["competitors"][0].delete("team")

      expect_changed("events" => [changed])
    end

    it "raises without competitions" do
      expect_changed("events" => [event.merge("competitions" => [])])
    end

    it "raises when a situation field changes type" do
      expect_changed("events" => [event(situation: situation(down: "2nd"))])
    end
  end

  it "sends no cookie, even with the Fantasy cookies configured" do
    config.espn_s2 = "s2-secret"
    config.espn_swid = "{swid-secret}"
    stub_scoreboard(fixture)
    allow(SportsIngest).to receive(:configuration).and_return(config)

    scoreboard.current
    SportsIngest::NFL.scores(client: SportsIngest::NFL::Client.new)

    expect(a_request(:get, url)).to have_been_made.twice
    expect(a_request(:get, url).with { |r| r.headers.key?("Cookie") }).not_to have_been_made
  end

  it "keeps scores fresh for TTL seconds by default" do
    raw = described_class.new.instance_variable_get(:@client).instance_variable_get(:@http)

    expect(raw.send(:ttl)).to eq(described_class::TTL)
  end
end
