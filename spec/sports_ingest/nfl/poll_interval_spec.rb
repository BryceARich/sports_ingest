# frozen_string_literal: true

require "sports_ingest/nfl"

RSpec.describe SportsIngest::NFL::PollInterval do
  def score(phase)
    SportsIngest::NFL::GameScore.new(id: "1", start_time: "2026-12-25T01:15Z", phase: phase,
      home_team: {id: "6", tri_code: "DAL"}, away_team: {id: "21", tri_code: "PHI"})
  end

  it "has a wait for every phase" do
    expect(described_class::SECONDS.keys).to match_array(SportsIngest::NFL::GameScore::PHASES)
  end

  {pre: 60, in_progress: 10, end_of_quarter: 30, halftime: 30, overtime: 10, final: nil}.each do |phase, seconds|
    it "is #{seconds.inspect} for #{phase}" do
      expect(described_class.for(score(phase))).to eq(seconds)
    end
  end

  it "rejects other input" do
    expect { described_class.for(:final) }.to raise_error(ArgumentError, /GameScore/)
    expect { described_class.for_phase(:warmup) }.to raise_error(ArgumentError, /warmup/)
  end
end
