# frozen_string_literal: true

require "json"

RSpec.describe SportsIngest::Teams do
  let(:teams) { described_class.all }

  it "has the 32 NHL teams, sorted by tri-code" do
    expect(teams.size).to eq(32)
    expect(teams.map(&:tri_code)).to eq(teams.map(&:tri_code).sort)
    expect(teams.map(&:id).uniq.size).to eq(32)
    expect(teams).to be_frozen
  end

  it "splits the teams into two conferences of 16 and four divisions of 8" do
    expect(teams.group_by(&:conference).transform_values(&:size)).to eq("Eastern" => 16, "Western" => 16)
    expect(teams.group_by(&:division).transform_values(&:size))
      .to eq("Atlantic" => 8, "Metropolitan" => 8, "Central" => 8, "Pacific" => 8)
  end

  %i[nhl advanced_stats salary_cap espn].each do |source|
    it "resolves all 32 teams from their #{source} codes" do
      teams.each do |team|
        expect(team.codes_for(source)).not_to be_empty, "#{team.tri_code} has no #{source} code"
        team.codes_for(source).each do |code|
          expect(described_class.fetch(code, source: source)).to eq(team)
          expect(described_class.fetch(code)).to eq(team)
        end
      end
    end
  end

  it "maps the codes the sources disagree on" do
    {
      "TBL" => ["T.B", "TB"], "NJD" => ["N.J", "NJ"], "LAK" => ["L.A", "LA"],
      "SJS" => ["S.J", "SJ"], "UTA" => ["UTA", "UTAH"]
    }.each do |tri_code, (eh, espn)|
      expect(described_class.fetch(eh, source: :advanced_stats).tri_code).to eq(tri_code)
      expect(described_class.fetch(espn, source: :espn).tri_code).to eq(tri_code)
    end
  end

  it "ignores case, spaces, punctuation and accents" do
    expect(described_class.fetch(" t.b ").tri_code).to eq("TBL")
    expect(described_class.fetch(:sjs).tri_code).to eq("SJS")
    expect(described_class.fetch("Montreal Canadiens").tri_code).to eq("MTL")
    expect(described_class.fetch("st louis blues").tri_code).to eq("STL")
  end

  it "matches only the given source's codes when a source is given" do
    expect(described_class.find("LAK", source: :espn)).to be_nil
    expect(described_class.find("LA", source: :nhl)).to be_nil
    expect(described_class.find("Tampa Bay Lightning", source: :nhl)).to be_nil
  end

  it "returns nil from find and raises NotFound from fetch for an unknown code" do
    expect(described_class.find("XYZ")).to be_nil
    expect { described_class.fetch("XYZ") }.to raise_error(SportsIngest::NotFound, /"XYZ"/)
    expect { described_class.fetch("XYZ", source: :espn) }.to raise_error(SportsIngest::NotFound, /in espn/)
  end

  it "rejects unknown sources and sports" do
    expect { described_class.find("TBL", source: :yahoo) }.to raise_error(ArgumentError, /yahoo/)
    expect { described_class.all(sport: :curling) }.to raise_error(ArgumentError, /curling/)
  end

  it "finds a team by a source's ID" do
    expect(described_class.find_by_source_id(:nhl, 68).name).to eq("Utah Mammoth")
    expect(described_class.find_by_source_id("espn", "20").tri_code).to eq("TBL")
    expect(described_class.find_by_source_id(:nhl, 59)).to be_nil
  end

  it "matches ESPN's recorded football team list" do
    path = File.expand_path("../fixtures/nfl/teams.json", __dir__)
    recorded = JSON.parse(File.read(path, encoding: "UTF-8")).to_h do |team|
      colors = ["##{team["color"]}".upcase, "##{team["alternateColor"]}".upcase]
      # ESPN lists Denver's navy first; the table leads with orange (ADR 0167).
      colors.reverse! if team["abbreviation"] == "DEN"
      [team["id"], [team["abbreviation"], team["displayName"], *colors]]
    end
    table = described_class.all(sport: :football).to_h do |team|
      [team.id, [team.tri_code, team.name, *team.colors.values_at(:primary, :secondary)]]
    end

    expect(table).to eq(recorded)
  end

  describe "college football" do
    let(:teams) { described_class.all(sport: :football, league: :ncaaf) }
    let(:recorded) do
      JSON.parse(File.read(File.expand_path("../fixtures/nfl/college_teams.json", __dir__), encoding: "UTF-8"))
    end

    def college(code) = described_class.fetch(code, sport: :football, league: :ncaaf)

    it "matches ESPN's recorded teams and conferences" do
      conferences = recorded["conferences"].flat_map do |conference|
        in_divisions = conference["divisions"].flat_map do |division|
          division["teams"].map { |id| [id, [conference["name"], division["name"]]] }
        end
        conference["teams"].map { |id| [id, [conference["name"], nil]] } + in_divisions
      end.to_h
      expected = recorded["teams"].to_h do |team|
        colors = ["##{team["color"]}".upcase, "##{team["alternateColor"]}".upcase]
        [team["id"], [*team.values_at("abbreviation", "displayName", "location", "name", "shortDisplayName"),
          *colors, *conferences.fetch(team["id"])]]
      end
      table = teams.to_h do |team|
        [team.id, [team.tri_code, team.name, team.place_name, team.common_name, team.short_name,
          *team.colors.values_at(:primary, :secondary), team.conference, team.division]]
      end

      expect(table).to eq(expected)
    end

    it "finds all 138 FBS teams by code and ESPN ID" do
      expect(teams.size).to eq(138)
      teams.each do |team|
        expect(team.league).to eq(:ncaaf)
        expect(college(team.tri_code)).to eq(team)
        expect(described_class.find_by_source_id(:espn, team.id, sport: :football, league: :ncaaf)).to eq(team)
      end
    end

    it "keeps long codes and punctuation as ESPN gives them" do
      expect(college("wash").tri_code).to eq("WASH")
      expect(college("TA&M").tri_code).to eq("TA&M")
      expect(college("M-OH").tri_code).to eq("M-OH")
    end

    it "is apart from the NFL's table" do
      expect(described_class.find("MICH", sport: :football)).to be_nil
      expect(described_class.fetch("DAL", sport: :football).league).to eq(:nfl)
      expect(described_class.find("DAL", sport: :football, league: :ncaaf)).to be_nil
    end

    it "lets only a college team go without a division, and fills in the league and short name" do
      row = {sport: :football, id: "1", tri_code: "AAA", name: "A Team", place_name: "A", common_name: "Team",
             conference: "C", colors: {primary: "#000000", secondary: "#FFFFFF"}}
      pro = SportsIngest::Team.new(**row, division: "C East")

      expect([pro.league, pro.short_name]).to eq([:nfl, "Team"])
      expect(SportsIngest::Team.new(**row, league: :ncaaf).division).to be_nil
      expect { SportsIngest::Team.new(**row) }.to raise_error(ArgumentError, /division/)
      expect { SportsIngest::Team.new(**row, league: :cfl) }.to raise_error(ArgumentError, /cfl/)
    end

    it "rejects a league the sport has no table for" do
      expect { described_class.all(league: :ncaaf) }.to raise_error(ArgumentError, /ncaaf/)
      expect { described_class.all(sport: :football, league: :cfl) }.to raise_error(ArgumentError, /cfl/)
    end
  end

  it "gives every team well-formed colors" do
    teams.each do |team|
      expect(team.colors.keys).to eq(%i[primary secondary])
      expect(team.colors.values).to all(match(/\A#[0-9A-F]{6}\z/))
    end
  end

  describe "football" do
    let(:teams) { described_class.all(sport: :football) }

    it "has the 32 NFL teams, sorted by code, with unique IDs" do
      expect(teams.size).to eq(32)
      expect(teams.map(&:tri_code)).to eq(teams.map(&:tri_code).sort)
      expect(teams.map(&:id).uniq.size).to eq(32)
      expect(teams.map(&:sport)).to all(eq(:football))
    end

    it "splits the teams into two conferences of 16 and eight divisions of 4" do
      expect(teams.group_by(&:conference).transform_values(&:size)).to eq("AFC" => 16, "NFC" => 16)

      divisions = %w[AFC NFC].product(%w[East North South West]).map { |parts| parts.join(" ") }
      expect(teams.group_by(&:division).transform_values(&:size)).to eq(divisions.to_h { |name| [name, 4] })
      expect(teams).to all(satisfy { |team| team.division.start_with?("#{team.conference} ") })
    end

    it "resolves every team by code, full name, ESPN ID and nflverse code" do
      teams.each do |team|
        expect(described_class.fetch(team.tri_code, sport: :football)).to eq(team)
        expect(described_class.fetch(team.tri_code, source: :espn, sport: :football)).to eq(team)
        expect(described_class.fetch(team.name, sport: :football)).to eq(team)
        expect(described_class.find_by_source_id(:espn, team.id, sport: :football)).to eq(team)

        expect(team.codes_for(:nflverse)).not_to be_empty, "#{team.tri_code} has no nflverse code"
        team.codes_for(:nflverse).each do |code|
          expect(described_class.fetch(code, source: :nflverse, sport: :football)).to eq(team)
        end
      end
    end

    it "resolves two-letter codes and the codes nflverse spells differently" do
      {"KC" => "KC", "gb" => "GB", "LA" => "LAR", "WAS" => "WSH"}.each do |code, tri_code|
        expect(described_class.fetch(code, sport: :football).tri_code).to eq(tri_code)
      end
    end

    it "keeps the codes both sports use apart, with hockey as the default" do
      shared = teams.map(&:tri_code) & described_class.all.map(&:tri_code)

      expect(shared).to match_array(%w[BUF CAR CHI DAL DET MIN PHI PIT SEA WSH])
      shared.each do |code|
        expect(described_class.fetch(code).sport).to eq(:hockey)
        expect(described_class.fetch(code, sport: :football).sport).to eq(:football)
      end
    end

    it "puts Denver's orange first, unlike ESPN" do
      expect(described_class.fetch("DEN", sport: :football).colors).to eq(primary: "#FC4C02", secondary: "#0A2343")
    end

    it "keeps names and IDs apart too" do
      expect(described_class.find("Denver Broncos")).to be_nil
      expect(described_class.find_by_source_id(:espn, 7).name).to eq("Carolina Hurricanes")
      expect(described_class.find_by_source_id(:espn, 7, sport: :football).name).to eq("Denver Broncos")
    end

    it "reads a team back from its JSON unchanged" do
      team = described_class.fetch("LAR", sport: :football)

      expect(SportsIngest::Team.from_h(JSON.parse(team.to_json))).to eq(team)
    end
  end

  describe "against the NHL's own team data" do
    let(:client) do
      SportsIngest::HTTP::Client.new(source: :nhl,
        rate_limiter: SportsIngest::HTTP::RateLimiter.new(interval: 0, sleeper: ->(_) {}))
    end

    it "matches the standings' codes, names, conferences and divisions",
      vcr: {cassette_name: "nhl/standings_2026_11_22"} do
      rows = JSON.parse(client.get("https://api-web.nhle.com/v1/standings/2026-11-22").body).fetch("standings")

      expect(rows.size).to eq(32)
      rows.each do |row|
        team = described_class.fetch(row.dig("teamAbbrev", "default"), source: :nhl)
        expect(team).to have_attributes(
          name: row.dig("teamName", "default"), common_name: row.dig("teamCommonName", "default"),
          conference: row.fetch("conferenceName"), division: row.fetch("divisionName")
        )
      end
    end

    it "matches the stats API's team IDs", vcr: {cassette_name: "nhl/stats_team"} do
      rows = JSON.parse(client.get("https://api.nhle.com/stats/rest/en/team").body).fetch("data")
      pairs = rows.map { |row| [row.fetch("id").to_s, row.fetch("triCode")] }

      teams.each do |team|
        expect(pairs).to include([team.id, team.tri_code])
        expect(rows.find { |row| row.fetch("id").to_s == team.id }.fetch("fullName")).to eq(team.name)
      end
    end
  end
end
