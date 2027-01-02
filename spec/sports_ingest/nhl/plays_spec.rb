# frozen_string_literal: true

require "sports_ingest/nhl"
require "json"

RSpec.describe SportsIngest::NHL::Plays do
  subject(:plays) { described_class.new(client: client) }

  let(:config) { SportsIngest::Configuration.new(env: {}).tap { |c| c.raw_cache = :off } }
  let(:http) do
    SportsIngest::HTTP::Client.new(source: :nhl, max_retries: 0, configuration: config,
      rate_limiter: SportsIngest::HTTP::RateLimiter.new(interval: 0, sleeper: ->(_) {}))
  end
  let(:client) { SportsIngest::NHL::Client.new(http: http) }

  describe "a finished game", vcr: {cassette_name: "nhl/play_by_play_2026020378", allow_playback_repeats: true} do
    let(:payload) { plays.payload(2026020378) }
    let(:all) { described_class.parse(payload) }
    let(:goals) { all.select(&:goal?) }

    def changed(payload)
      copy = JSON.parse(JSON.generate(payload))
      yield copy.fetch("plays")
      described_class.parse(copy)
    end

    it "lists the plays in order, with team, scorer and the score after each" do
      expect(all.map(&:sequence)).to eq(all.map(&:sequence).sort)
      expect(goals.size).to eq(5)
      expect(goals.first).to have_attributes(id: 105, period: 1, time_in_period: "04:59", clock: "15:01", side: :home,
        team_id: 1, scorer_id: 8478414, home_score: 1, away_score: 0)
      expect(goals.first.team).to match(/\A[A-Z]{3}\z/)
      expect(all.first).to have_attributes(home_score: 0, away_score: 0)
      expect(all.last).to have_attributes(home_score: 3, away_score: 2)
    end

    it "says what each penalty was for, and nothing of the kind on any other play" do
      penalties = all.select { |play| play.type == "penalty" }

      expect(penalties.map(&:infraction)).to eq(%w[holding hooking delaying-game-puck-over-glass tripping cross-checking])
      expect(penalties.first).to have_attributes(severity: "MIN", penalty_minutes: 2, penalized_player_id: 8478542)
      expect((all - penalties).flat_map { |play| [play.infraction, play.severity, play.penalty_minutes, play.penalized_player_id] }.uniq).to eq([nil])
    end

    it "passes a new infraction through, and reads a bench penalty with no player" do
      changed_penalties = changed(payload) do |list|
        first, second = list.select { |play| play["typeDescKey"] == "penalty" }
        first["details"]["descKey"] = "not-seen-before"
        second["details"].delete("committedByPlayerId")
        second["details"]["typeCode"] = "BEN"
      end.select { |play| play.type == "penalty" }

      expect(changed_penalties.first.infraction).to eq("not-seen-before")
      expect(changed_penalties[1]).to have_attributes(severity: "BEN", penalized_player_id: nil)
    end

    it "reads an empty infraction or severity as none, keeping the rest of the game" do
      blanked = changed(payload) do |list|
        list.find { |play| play["typeDescKey"] == "penalty" }["details"].merge!("descKey" => "", "typeCode" => "")
      end

      expect(blanked.size).to eq(all.size)
      expect(blanked.find { |play| play.type == "penalty" }).to have_attributes(infraction: nil, severity: nil, penalty_minutes: 2)
    end

    it "reads a saved game back into the same plays" do
      expect(described_class.parse(JSON.parse(JSON.generate(payload)))).to eq(all)
    end

    it "reads a game in progress and one with no plays yet" do
      expect(changed(payload) { |list| list.slice!(20..) }.size).to eq(20)
      expect(changed(payload, &:clear)).to eq([])
    end

    it "keeps a goal's ID when its scorer is corrected" do
      corrected = changed(payload) { |list| list.find { |play| play["eventId"] == 105 }["details"]["scoringPlayerId"] = 1 }

      expect(corrected.find { |play| play.id == 105 }.scorer_id).to eq(1)
    end

    it "drops an overturned goal" do
      last = goals.last.id
      without = changed(payload) { |list| list.reject! { |play| play["eventId"] == last } }

      expect(without.select(&:goal?).size).to eq(4)
      expect(without.map(&:id)).not_to include(last)
    end

    it "refuses a goal with a missing or text score, and a missing clock" do
      [["details", "homeScore", nil], ["details", "homeScore", "1"], [nil, "timeRemaining", nil]].each do |inside, key, value|
        expect do
          changed(payload) do |list|
            goal = list.find { |play| play["eventId"] == 105 }
            (inside ? goal.fetch(inside) : goal)[key] = value
          end
        end.to raise_error(SportsIngest::SourceChangedError)
      end
    end

    it "doesn't count a shootout goal, and gives no scorer to other plays" do
      shot = changed(payload) { |list| list.find { |play| play["eventId"] == 105 }["periodDescriptor"]["periodType"] = "SO" }

      expect(shot.select(&:goal?).size).to eq(4)
      expect(shot.find { |play| play.id == 105 }).to have_attributes(goal?: false, home_score: 0, away_score: 0)
      expect(all.reject { |play| play.type == "goal" }.map(&:scorer_id).uniq).to eq([nil])
    end

    it "sorts by the NHL's order" do
      expect(changed(payload, &:reverse!)).to eq(all)
    end

    it "gives no team for an ID that is neither side's" do
      odd = changed(payload) { |list| list.find { |play| play["typeDescKey"] == "faceoff" }["details"]["eventOwnerTeamId"] = 9999 }

      expect(odd.find { |play| play.team_id == 9999 }).to have_attributes(team: nil, side: nil)
    end

    it "is what NHL.plays and NHL.play_by_play return" do
      expect(SportsIngest::NHL.plays(2026020378, client: client)).to eq(all)
      expect(SportsIngest::NHL.play_by_play(2026020378, client: client)).to eq(payload)
    end
  end

  it "refuses an ID that isn't digits, and a payload with another shape" do
    expect { plays.payload("../x") }.to raise_error(ArgumentError, /all digits/)
    expect { described_class.parse({"id" => 1}) }.to raise_error(SportsIngest::SourceChangedError)
  end
end
