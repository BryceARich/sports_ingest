# frozen_string_literal: true

require "sports_ingest/espn"
require "sports_ingest/nhl"

RSpec.describe SportsIngest::ESPN::PlayerMap do
  def nhl_player(id, first, last, position, team, born)
    SportsIngest::NHL::Player.new(
      ref: {sport: :hockey, canonical_id: id}, first_name: first, last_name: last, position: position,
      team: team, birth_date: born, sweater_number: nil, shoots_catches: nil, height_inches: nil,
      weight_pounds: nil, birth_city: nil, birth_state_province: nil, birth_country: nil, headshot: nil
    )
  end

  # ESPN's pool and roster models carry these fields; the map reads only them.
  def espn_player(id, name, team_id: 0, position_id: nil)
    SportsIngest::ESPN::Read::PlayerStats.new(player_id: id, full_name: name, pro_team_id: team_id,
      default_position_id: position_id, eligible_slots: [], game: :hockey, season: 2026, stats: {})
  end

  # Real NHL players. The two Elias Petterssons share a team, so position has to tell them apart.
  let(:known) do
    [
      nhl_player(8480012, "Elias", "Pettersson", "C", "VAN", "1998-11-12"),
      nhl_player(8483678, "Elias", "Pettersson", "D", "VAN", "2004-02-16"),
      nhl_player(8478402, "Connor", "McDavid", "C", "EDM", "1997-01-13"),
      nhl_player(8478427, "Sebastian", "Aho", "C", "CAR", "1997-07-26"),
      nhl_player(8480222, "Sebastian", "Aho", "D", "NYI", "1996-02-17")
    ]
  end
  let(:matcher) { SportsIngest::Identity::Matcher.new(known) }
  let(:hockey) { described_class.new(game: :hockey, matcher: matcher) }

  # ESPN's team IDs: Vancouver 22, Edmonton 6 (see Teams::Hockey).
  describe "hockey" do
    it "matches a center by name, position and team, and keeps ESPN's ID on the ref" do
      match = hockey.match(espn_player(4_000_001, "Elias Pettersson", team_id: 22, position_id: 1))

      expect([match.ref.canonical_id, match.reason, match.confidence]).to eq(["8480012", :name_position_team, :medium])
      expect(match.ref.source_id(:espn)).to eq("4000001")
    end

    it "tells a defenseman with the same name apart by position" do
      match = hockey.match(espn_player(4_000_002, "Elias Pettersson", team_id: 22, position_id: 4))

      expect(match.ref.canonical_id).to eq("8483678")
    end

    it "treats a winger as a forward, so it matches a center on the same team" do
      match = hockey.match(espn_player(4_000_003, "Connor McDavid", team_id: 6, position_id: 3))

      expect(match.ref.canonical_id).to eq("8478402")
    end

    it "matches a free agent (team 0) by name when only one player has it" do
      match = hockey.match(espn_player(4_000_004, "Connor McDavid"))

      expect([match.ref.canonical_id, match.reason]).to eq(["8478402", :unique_name])
    end

    it "reports a name several players share as ambiguous, with the candidates, rather than guessing" do
      match = hockey.match(espn_player(4_000_006, "Sebastian Aho"))

      expect(match).not_to be_matched
      expect(match.reason).to eq(:ambiguous)
      expect(match.candidates.map(&:canonical_id)).to eq(["8478427", "8480222"])
    end

    it "still matches by name when the team isn't in the table, using only the rules that don't need it" do
      match = hockey.match(espn_player(4_000_008, "Elias Pettersson", team_id: 999, position_id: 1))

      expect([match.ref.canonical_id, match.reason]).to eq(["8480012", :unique_name])
    end

    it "reports a record with no name as unmatched, without asking the matcher" do
      match = hockey.match(espn_player(4_000_007, nil, team_id: 22))

      expect([match.matched?, match.reason, match.detail]).to eq([false, :no_match, "ESPN player 4000007 has no name"])
    end

    it "matches many players in order" do
      results = hockey.match_all([espn_player(4_000_009, "Connor McDavid", team_id: 6, position_id: 1),
        espn_player(4_000_010, "Elias Pettersson", team_id: 22, position_id: 1)])

      expect(results.map { it.ref&.canonical_id }).to eq(["8478402", "8480012"])
    end

    it "needs a matcher" do
      expect { described_class.new(game: :hockey) }.to raise_error(ArgumentError, /needs a matcher/)
    end

    it "refuses a matcher built for another sport" do
      football_player = Struct.new(:ref, :full_name, :birth_date, :position, :team)
      football = SportsIngest::Identity::Matcher.new([
        football_player.new(SportsIngest::Identity::PlayerRef.new(sport: :football, canonical_id: "00-0033873"),
          "Patrick Mahomes", nil, "QB", "KC")
      ])

      expect { described_class.new(game: :hockey, matcher: football) }.to raise_error(ArgumentError, /football/)
    end
  end

  describe "#birth_date" do
    it "returns the matched NHL player's birth date" do
      date = hockey.birth_date(espn_player(4_000_005, "Connor McDavid", team_id: 6, position_id: 1))

      expect(date).to eq(Date.new(1997, 1, 13))
    end

    it "returns nil for an unmatched player" do
      expect(hockey.birth_date(espn_player(4_000_006, "Nobody Atall", team_id: 6, position_id: 1))).to be_nil
    end

    it "returns nil when the matched NHL player has no birth date" do
      undated = described_class.new(game: :hockey, matcher: SportsIngest::Identity::Matcher.new(
        [nhl_player(8478402, "Connor", "McDavid", "C", "EDM", nil)]
      ))

      expect(undated.birth_date(espn_player(4_000_007, "Connor McDavid", team_id: 6, position_id: 1))).to be_nil
    end

    it "returns nil for an ambiguous name" do
      expect(hockey.birth_date(espn_player(4_000_008, "Sebastian Aho"))).to be_nil
    end

    it "returns nil when an override names a player the matcher doesn't know" do
      overrides = SportsIngest::Identity::Overrides.new([{source: "espn", source_id: "4000009", canonical_id: "8478402"}])
      map = described_class.new(game: :hockey, matcher: SportsIngest::Identity::Matcher.new(
        [nhl_player(8478427, "Sebastian", "Aho", "C", "CAR", "1997-07-26")], overrides: overrides
      ))
      player = espn_player(4_000_009, "Connor McDavid")

      expect(map.match(player).ref.canonical_id).to eq("8478402")
      expect(map.birth_date(player)).to be_nil
    end

    it "is hockey only" do
      football = described_class.new(game: :football, id_map: Object.new)

      expect { football.birth_date(espn_player(1, "Patrick Mahomes")) }.to raise_error(ArgumentError, /hockey only/)
    end
  end

  describe "football" do
    let(:id_map) { double("id_map") }
    let(:football) { described_class.new(game: :football, id_map: id_map) }

    it "maps an ESPN ID to the GSIS ID through the nflverse table" do
      allow(id_map).to receive(:gsis_id).with(source: :espn, id: 4241479).and_return("00-0036389")

      match = football.match(espn_player(4241479, "Patrick Mahomes"))

      expect([match.ref.sport, match.ref.canonical_id, match.ref.source_id(:espn)])
        .to eq([:football, "00-0036389", "4241479"])
      expect([match.reason, match.confidence]).to eq([:source_id, :exact])
    end

    it "reports an ID the table doesn't map (missing or shared) as unmatched" do
      allow(id_map).to receive(:gsis_id).and_return(nil)

      match = football.match(espn_player(999, "Nobody"))

      expect(match).not_to be_matched
      expect(match.detail).to include("no nflverse GSIS ID for ESPN ID 999")
    end

    it "needs an ID table" do
      expect { described_class.new(game: :football) }.to raise_error(ArgumentError, /id_map/)
    end
  end

  it "rejects an unknown game" do
    expect { described_class.new(game: :baseball) }.to raise_error(ArgumentError, /game must be one of/)
  end

  it "doesn't show its players when inspected" do
    expect(hockey.inspect).to eq("#<SportsIngest::ESPN::PlayerMap game=:hockey>")
  end
end
