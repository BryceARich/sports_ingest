# frozen_string_literal: true

require "date"
require "json"
require "sports_ingest/ncaaf"

# Offline. The fixtures are college games captured on 2027-01-01, trimmed to the fields the gem reads.
# All had finished; no college game has been seen live.
RSpec.describe SportsIngest::NCAAF do
  let(:config) { SportsIngest::Configuration.new(env: {}).tap { |c| c.raw_cache = :off } }
  let(:client) do
    described_class::Client.new(http: SportsIngest::HTTP::Client.new(source: :ncaaf, max_retries: 0, configuration: config,
      rate_limiter: SportsIngest::HTTP::RateLimiter.new(interval: 0, sleeper: ->(_) {})))
  end
  let(:base) { described_class::Client::BASE_URL }

  def fixture(name) = File.read(File.expand_path("../fixtures/nfl/#{name}.json", __dir__), encoding: "UTF-8")

  def stub(url, body) = stub_request(:get, url).to_return(status: 200, headers: {"Content-Type" => "application/json"}, body: body)

  describe ".scores" do
    let(:games) do
      stub("#{base}/scoreboard?groups=80&limit=500", fixture("college_scoreboard"))
      described_class.scores(client: client).to_h { |game| [game.id, game] }
    end

    it "gives each side's college team, short name and poll rank" do
      home = games.fetch("401856634").home_team

      expect([home.tri_code, home.name, home.rank, home.league]).to eq(["ALA", "Alabama", 13, :ncaaf])
      expect(home.team.name).to eq("Alabama Crimson Tide")
      expect(games.fetch("401856634").away_team.rank).to be_nil
    end

    it "returns a game against a team outside FBS, with that side's code and name" do
      outsider = games.values.flat_map { |game| [game.home_team, game.away_team] }.find { |side| side.team.nil? }

      expect([outsider.tri_code, outsider.name]).to all(be_a(String))
    end

    it "reads overtime" do
      expect(games.fetch("401862694").quarter).to eq(7)
      expect(games.fetch("401862694")).to be_final
    end

    it "asks for one day's games" do
      request = stub("#{base}/scoreboard?groups=80&limit=500&dates=20260905", '{"events":[]}')

      expect(described_class.scores(date: Date.new(2026, 9, 5), client: client)).to eq([])
      expect(request).to have_been_requested
    end

    it "names the league when the payload changes shape" do
      stub("#{base}/scoreboard?groups=80&limit=500", "{}")

      expect { described_class.scores(client: client) }.to raise_error(SportsIngest::SourceChangedError, /NCAAF/)
    end
  end

  describe ".plays" do
    def plays(id)
      stub("#{base}/summary?event=#{id}", JSON.generate(JSON.parse(fixture("college_plays")).fetch(id)))
      described_class.plays(id, client: client)
    end

    def marks(id) = plays(id).flat_map(&:marks)

    def points(id)
      marks(id).group_by(&:team_id).transform_values do |list|
        list.sum { |mark| {touchdown: 6, field_goal: 3, two_point: 2, safety: 2}.fetch(mark.kind, 0) }
      end
    end

    it "marks overtime scores for the side that made them, whatever the running score says" do
      # ESPN gives both first-overtime touchdowns the score after both.
      expect(points("401862694")).to eq("2643" => 14, "2429" => 12)
      expect(marks("401862694").select { |mark| mark.kind == :two_point }.map(&:player)).to eq(["Whit Hobgood"])
    end

    it "marks a muffed punt the kicking team recovered" do
      expect(marks("401858433").select { |mark| mark.kind == :fumble_recovery }.map(&:team_id)).to eq(["68"])
    end

    it "marks both college interception play types, with the player" do
      expect(marks("401858432").map { |mark| [mark.kind, mark.team_id, mark.player] }).to contain_exactly(
        [:interception, "194", "T.Alford"], [:interception, "2050", "C.Franklin"]
      )
    end
  end
end
