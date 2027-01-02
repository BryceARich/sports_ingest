# frozen_string_literal: true

require "sports_ingest/nhl"
require_relative "../../script/lib/live_check"

RSpec.describe LiveCheck do
  # Answers each path with a canned payload; no network.
  let(:client) do
    Class.new do
      attr_reader :calls

      def initialize(payloads)
        @payloads = payloads
        @calls = []
      end

      def get_json(path, params: {})
        answer(path, params)
      end

      def stats_json(path, params: {})
        answer(path, params)
      end

      def season_params(**)
        SportsIngest::NHL::Client.new(http: nil).season_params(**)
      end

      def answer(path, params)
        @calls << [path, params]
        payload = @payloads.fetch(path)
        raise payload if payload.is_a?(Exception)
        payload
      end
    end
  end

  let(:check) { described_class::Check.new(name: "skater", host: :stats, path: "skater/summary", rows: ["data"], keys: %w[playerId points]) }

  it "checks the header row of each nflverse file for the columns the gem reads" do
    require "sports_ingest/nflverse"
    checks = described_class.nflverse_checks
    http = Object.new
    body = "\uFEFF#{checks.flat_map(&:keys).uniq.join(",")}\n1,2\n".b
    http.define_singleton_method(:get) { |_| Struct.new(:body).new(body) }

    expect(described_class.run(http, checks: checks).map(&:ok)).to eq([true] * 4)

    renamed = body.sub(",team,", ",squad,")
    http.define_singleton_method(:get) { |_| Struct.new(:body).new(renamed) }
    expect(described_class.run(http, checks: checks).reject(&:ok).map(&:detail).uniq).to eq(["missing fields: team"])
  end

  it "passes when the first row has the expected fields" do
    result = described_class.run_one(client.new("skater/summary" => {"data" => [{"playerId" => 1, "points" => 2}]}), check)
    expect(result).to have_attributes(ok: true, status: 200)
  end

  it "fails and names the missing fields" do
    result = described_class.run_one(client.new("skater/summary" => {"data" => [{"playerId" => 1}]}), check)
    expect(result).to have_attributes(ok: false, detail: "missing fields: points")
  end

  it "fails when the rows are empty or absent" do
    expect(described_class.run_one(client.new("skater/summary" => {"data" => []}), check).ok).to be(false)
    expect(described_class.run_one(client.new("skater/summary" => {}), check).ok).to be(false)
  end

  it "carries the status and the API's error code from an HTTP error" do
    error = SportsIngest::HTTPError.new('HTTP 400: {"message":"Unsupported request (SEASON)"}', status: 400)
    result = described_class.run_one(client.new("skater/summary" => error), check)
    expect(result).to have_attributes(ok: false, status: 400, detail: /Unsupported request \(SEASON\)/)
  end

  it "reports a 404 with its status, not as no response" do
    result = described_class.run_one(client.new("skater/summary" => SportsIngest::NotFound.new("gone")), check)
    expect(result).to have_attributes(ok: false, status: 404)
  end

  it "asks the stats API for one row in the shape the gem sends" do
    fake = client.new("skater/summary" => {"data" => [{"playerId" => 1, "points" => 2}]})
    described_class.run_one(fake, check)
    expect(fake.calls.first.last).to include(limit: 1, isAggregate: false, isGame: false)
  end

  describe ".report" do
    it "says everything passed" do
      ok = described_class::Result.new(check: check, ok: true, status: 200, detail: "ok")
      expect(described_class.report([ok])).to eq("All 1 endpoints answered with the expected fields.")
    end

    it "tables the failures with endpoint, status and error" do
      bad = described_class::Result.new(check: check, ok: false, status: 400, detail: "Unsupported request (SEASON)")
      expect(described_class.report([bad])).to include("| `skater` | `skater/summary` | 400 | Unsupported request (SEASON) |")
    end
  end

  it "covers every NHL path the gem reads, on both hosts" do
    expect(described_class::CHECKS.map(&:host).uniq).to contain_exactly(:web, :stats)
    expect(described_class::CHECKS.select { |c| c.host == :stats }.map(&:path))
      .to include("skater/summary", "skater/realtime", "goalie/summary")
  end
end
