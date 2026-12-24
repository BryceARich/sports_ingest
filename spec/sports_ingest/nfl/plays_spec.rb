# frozen_string_literal: true

require "json"
require "sports_ingest/nfl"

# Offline. Plays are invented, in the shape of ESPN's summary; no game in progress has been seen.
RSpec.describe SportsIngest::NFL::Plays do
  # Home team 6 against away team 21.
  def play(id, type: "5", text: "Rush up the middle.", home: 0, away: 0, from: "6", to: from, scoring: false,
    down: 1, yards: 75, pat: nil, clock: "12:34", quarter: 1)
    {
      "id" => "9#{id}", "sequenceNumber" => (id * 100).to_s, "type" => {"id" => type, "text" => "Type #{type}"},
      "text" => text, "homeScore" => home, "awayScore" => away, "scoringPlay" => scoring,
      "period" => {"number" => quarter}, "clock" => {"displayValue" => clock},
      "start" => {"down" => down, "distance" => 10, "yardsToEndzone" => yards, "team" => {"id" => from}},
      "end" => {"team" => {"id" => to}},
      "teamParticipants" => [{"id" => from, "type" => "offense"}, {"id" => (from == "6") ? "21" : "6", "type" => "defense"}]
    }.merge(pat ? {"pointAfterAttempt" => {"value" => pat}} : {})
  end

  def summary(plays, current: nil, scoring: [])
    competitors = [{"homeAway" => "home", "id" => "6"}, {"homeAway" => "away", "id" => "21"}]
    drives = {"previous" => [{"plays" => plays}]}
    drives["current"] = {"plays" => current} if current
    {"header" => {"competitions" => [{"competitors" => competitors}]}, "drives" => drives,
     "scoringPlays" => scoring.map { |id, text| {"id" => "9#{id}", "text" => text} }}
  end

  def read(body)
    client = instance_double(SportsIngest::NFL::Client)
    allow(client).to receive(:get_json).with("summary?event=401").and_return(body)
    SportsIngest::NFL.plays("401", client: client)
  end

  def marks(*plays, **options)
    read(summary(plays, **options)).last.marks.map { |m| [m.kind, m.team_id, m.player] }
  end

  it "reads a snap's quarter, clock, down, distance, spot and score" do
    expect(read(summary([play(1, home: 7, away: 3, quarter: 2)])).first).to have_attributes(id: "91", sequence: 100,
      quarter: 2, seconds_remaining: 754, type_id: "5", team_id: "6", down: 1, distance: 10, yards_to_endzone: 75,
      home_score: 7, away_score: 3, marks: [])
  end

  it "has no down, distance or spot for a play without a snap" do
    expect(read(summary([play(1, type: "21", down: -1, yards: 0)])).first)
      .to have_attributes(down: nil, distance: nil, yards_to_endzone: nil)
  end

  it "marks a touchdown with the scorer" do
    expect(marks(play(1, type: "67", home: 7, scoring: true), scoring: {1 => "Sam Doe 12 Yd pass from A B (C D Kick)"}))
      .to eq([[:touchdown, "6", "Sam Doe"]])
  end

  it "marks a field goal" do
    expect(marks(play(1, type: "59", away: 3, from: "21", scoring: true))).to eq([[:field_goal, "21", nil]])
  end

  it "marks a successful two-point try with the touchdown" do
    two = play(1, type: "67", home: 8, scoring: true, pat: 2)

    expect(marks(two, scoring: {1 => "Sam Doe 4 Yd pass from A B (A B Pass to Lee Ray for Two-Point Conversion)"}))
      .to eq([[:touchdown, "6", "Sam Doe"], [:two_point, "6", "Lee Ray"]])
  end

  it "marks a failed two-point try as the touchdown only" do
    expect(marks(play(1, type: "67", home: 6, scoring: true, pat: 0))).to eq([[:touchdown, "6", nil]])
  end

  it "marks a safety for the team that gets the points" do
    expect(marks(play(1, type: "20", away: 2, scoring: true))).to eq([[:safety, "21", nil]])
  end

  it "marks an interception for the defense, naming the interceptor" do
    pick = play(1, type: "26", to: "21", text: "Q.Back pass INTERCEPTED by D.Back at DAL 10.")

    expect(marks(pick)).to eq([[:interception, "21", "D.Back"]])
  end

  it "marks a turnover returned for a touchdown as both, turnover first" do
    pick = play(1, type: "36", away: 7, scoring: true, text: "Pass INTERCEPTED by D.Back. TOUCHDOWN.")

    expect(marks(pick, scoring: {1 => "Dee Back 40 Yd Interception Return (K Kick)"}))
      .to eq([[:interception, "21", "D.Back"], [:touchdown, "21", "Dee Back"]])
  end

  it "marks a fumble the defense recovers" do
    lost = play(1, type: "29", to: "21", text: "FUMBLES, RECOVERED by PHI-L.Backer at DAL 30.")

    expect(marks(lost)).to eq([[:fumble_recovery, "21", "L.Backer"]])
  end

  it "doesn't mark a fumble the offense recovers" do
    expect(marks(play(1, type: "9", text: "FUMBLES, recovered by DAL-R.Back."))).to eq([])
  end

  it "marks a muffed punt the kicking team recovers" do
    muff = play(1, type: "52", text: "Punt. MUFFS catch, RECOVERED by DAL-G.Unner at PHI 20.")

    expect(marks(muff)).to eq([[:fumble_recovery, "6", "G.Unner"]])
  end

  it "marks only what stood after a reversal" do
    reversed = play(1, type: "3", text: "Pass INTERCEPTED by D.Back. The ruling was challenged, and the play was REVERSED. Pass incomplete.")

    expect(marks(reversed)).to eq([])
  end

  it "includes the drive in progress, each play once, in order" do
    body = summary([play(2), play(1)], current: [play(3), play(2, home: 7)])

    expect(read(body).map { |p| [p.id, p.home_score] }).to eq([["91", 0], ["92", 7], ["93", 0]])
  end

  it "gives the same IDs on every read" do
    body = summary([play(1), play(2)])

    expect(read(body).map(&:id)).to eq(read(body).map(&:id))
  end

  it "is empty before the first play" do
    body = summary([])
    body.delete("drives")

    expect(read(body)).to eq([])
  end

  it "round-trips through the processed cache" do
    plays = read(summary([play(1, type: "59", home: 3, scoring: true)]))
    cache = SportsIngest::Cache::Processed.new(store: SportsIngest::Cache::MemoryStore.new)
    cache.write("nfl/plays", plays, source: :nfl)

    expect(cache.read("nfl/plays", model: SportsIngest::NFL::Play).models).to eq(plays)
  end

  it "raises SourceChangedError for a play without an ID" do
    expect { read(summary([play(1).except("id")])) }.to raise_error(SportsIngest::SourceChangedError)
  end

  it "refuses an ID that isn't digits" do
    expect { SportsIngest::NFL.plays("401&x=1") }.to raise_error(ArgumentError)
  end
end
