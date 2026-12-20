# frozen_string_literal: true

require "sports_ingest/espn"

RSpec.describe SportsIngest::ESPN::Read::Positions do
  it "names positions per game, which differ from lineup slot IDs" do
    expect(described_class.name_for(:football, 1)).to eq("QB")
    expect(described_class.name_for(:ffl, "16")).to eq("D/ST")
    expect(described_class.name_for(:hockey, 5)).to eq("G")
  end

  it "names an unknown position position_<id>" do
    expect(described_class.name_for(:hockey, 9)).to eq("position_9")
  end

  it "rejects an unknown game or a non-integer ID" do
    expect { described_class.for(:curling) }.to raise_error(ArgumentError)
    expect { described_class.name_for(:hockey, "G") }.to raise_error(ArgumentError)
  end
end
