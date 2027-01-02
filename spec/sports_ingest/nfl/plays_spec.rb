# frozen_string_literal: true

require "json"
require "sports_ingest/nfl"

# Offline. Most plays are invented, in the shape of ESPN's summary; a few real ones from finished games
# are in spec/fixtures/nfl/plays.json. No game in progress has been seen.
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
    competitors = [{"homeAway" => "home", "id" => "6", "team" => {"abbreviation" => "DAL"}},
      {"homeAway" => "away", "id" => "21", "team" => {"abbreviation" => "PHI"}}]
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

  describe "penalty flags" do
    def flags(text, **options) = read(summary([play(1, text: text, **options)])).first.flags

    def called(text, **options) = flags(text, **options).map { |f| [f.infraction, f.team_id, f.player, f.status, f.yards] }

    it "reads an accepted flag, with the yards that were enforced" do
      text = "(Shotgun) Pass short left.PENALTY on DAL-T.Smith, Offensive Holding, 4 yards, enforced at DAL 8 - No Play."

      expect(called(text)).to eq([["offensive-holding", "6", "T.Smith", :accepted, 4]])
      expect(flags(text).first).to have_attributes(name: "Offensive Holding", recognized?: true)
    end

    it "reads two flags on one play, one of them declined" do
      text = "J.Doe to PHI 9.PENALTY on PHI-A.Roe, Face Mask, 15 yards, enforced at PHI 9.Penalty on PHI-B.Poe, Defensive Offside, declined."

      expect(called(text)).to eq([["face-mask", "21", "A.Roe", :accepted, 15], ["defensive-offside", "21", "B.Poe", :declined, nil]])
    end

    it "reads offsetting flags and a team's own flag" do
      text = "Penalty on DAL-T.Smith, Offensive Holding, offsetting, enforced at DAL 30 - No Play.Penalty on PHI, Defensive Too Many Men on Field, offsetting."

      expect(called(text)).to eq([["offensive-holding", "6", "T.Smith", :offsetting, nil],
        ["defensive-too-many-men-on-field", "21", nil, :offsetting, nil]])
    end

    it "reads a pre-snap flag, a spot foul and a flag after a score" do
      expect(called("(Shotgun) PENALTY on DAL-T.Smith, False Start, 5 yards, enforced at DAL 30 - No Play."))
        .to eq([["false-start", "6", "T.Smith", :accepted, 5]])
      expect(called("Pass deep right incomplete.PENALTY on PHI-A.Roe, Defensive Pass Interference, 38 yards, enforced at DAL 40 - No Play."))
        .to eq([["defensive-pass-interference", "21", "A.Roe", :accepted, 38]])
      expect(called("J.Doe for 11 yards, TOUCHDOWN.PENALTY on DAL-J.Doe, Unsportsmanlike Conduct, 15 yards, enforced between downs.", scoring: true, home: 6))
        .to eq([["unsportsmanlike-conduct", "6", "J.Doe", :accepted, 15]])
    end

    it "reads a kickoff foul, which has a spot in place of yards" do
      expect(called("Kicks 70 yards.Penalty on DAL-K.Kim, Kickoff Out of Bounds, placed at PHI 40."))
        .to eq([["kickoff-out-of-bounds", "6", "K.Kim", :accepted, nil]])
    end

    it "takes only the flags in the ruling that stands after a review" do
      text = "J.Doe run.PENALTY on DAL-T.Smith, Offensive Holding, 10 yards.Review, and the play was REVERSED.J.Doe run.PENALTY on PHI-A.Roe, Face Mask, 15 yards."

      expect(called(text).map(&:first)).to eq(["face-mask"])
    end

    it "keeps a flag it can't read, with its words, and one for a code that is neither team's" do
      unread = flags("Run.Penalty on DAL-T.Smith, Something New, picked up.").first

      expect(unread).to have_attributes(recognized?: false, infraction: nil, team_id: nil,
        text: "Penalty on DAL-T.Smith, Something New, picked up.")
      expect(called("Penalty on XYZ, Brand New Foul, 5 yards.")).to eq([["brand-new-foul", nil, nil, :accepted, 5]])
    end

    it "reads a superseded flag" do
      expect(called("Run.Penalty on DAL-T.Smith, Offensive Holding, superseded."))
        .to eq([["offensive-holding", "6", "T.Smith", :superseded, nil]])
    end

    it "maps the codes text writes differently from the team's own" do
      {"BLT" => "BAL", "LA" => "LAR", "WAS" => "WSH"}.each do |written, own|
        body = summary([play(1, text: "Penalty on #{written}, False Start, 5 yards.")])
        body["header"]["competitions"][0]["competitors"][0]["team"]["abbreviation"] = own

        expect(read(body).first.flags.map(&:team_id)).to eq(["6"])
      end
    end

    it "gives an unknown code no team when a side has no abbreviation" do
      body = summary([play(1, text: "Penalty on XYZ, False Start, 5 yards.")])
      body["header"]["competitions"][0]["competitors"][0]["team"].delete("abbreviation")

      expect(read(body).first.flags.map(&:team_id)).to eq([nil])
    end

    it "has no flags on a play without one" do
      expect(flags("Rush up the middle.")).to eq([])
    end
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

  describe "after a reversal" do
    def reversed(before, after) = "#{before} The ruling was challenged, and the play was REVERSED. #{after}"

    %w[26 36].each do |type|
      it "doesn't mark type #{type} when the interception was overturned" do
        expect(marks(play(1, type: type, to: "21", text: reversed("Pass INTERCEPTED by D.Back.", "Pass incomplete.")))).to eq([])
      end
    end

    %w[29 39].each do |type|
      it "doesn't mark type #{type} when the fumble was overturned" do
        text = reversed("FUMBLES, RECOVERED by PHI-L.Backer.", "Rush for 3 yards.")

        expect(marks(play(1, type: type, to: "21", text: text))).to eq([])
      end
    end

    it "doesn't mark a fumble the offense turned out to recover" do
      text = reversed("FUMBLES, RECOVERED by PHI-L.Backer.", "FUMBLES, recovered by DAL-R.Back.")

      expect(marks(play(1, type: "29", to: "21", text: text))).to eq([])
    end

    it "marks an interception the review gave, whatever the type says" do
      text = reversed("Pass incomplete.", "Pass INTERCEPTED by D.Back.")

      expect(marks(play(1, type: "3", to: "21", text: text))).to eq([[:interception, "21", "D.Back"]])
    end

    it "keeps a fumble that stood" do
      text = reversed("Rush for no gain.", "FUMBLES, RECOVERED by PHI-L.Backer.")

      expect(marks(play(1, to: "21", text: text))).to eq([[:fumble_recovery, "21", "L.Backer"]])
    end
  end

  it "doesn't mark the offense recovering its own fumble on a failed fourth down" do
    text = "Rush. FUMBLES. The ruling was challenged, and the play was REVERSED. Rush. FUMBLES, recovered by DAL-R.Back."

    expect(marks(play(1, to: "21", text: text))).to eq([])
  end

  it "doesn't mark a receiver recovering their own muff" do
    expect(marks(play(1, type: "52", to: "21", text: "Punt. MUFFS catch, recovered by PHI-R.Man."))).to eq([])
  end

  it "doesn't mark a receiver's own muff after a review" do
    text = "Punts. MUFFS catch, recovered by PHI-R.Man. The ruling was challenged, and the play was REVERSED. " \
      "Punts. MUFFS catch, recovered by PHI-R.Man."

    expect(marks(play(1, type: "52", to: "21", text: text))).to eq([])
  end

  it "keeps the defense's credit for an interception fumbled back for a touchdown" do
    pick = play(1, type: "26", home: 7, scoring: true, text: "INTERCEPTED by D.Back. FUMBLES, RECOVERED by DAL-O.Line.")

    expect(marks(pick)).to eq([[:interception, "21", "D.Back"], [:touchdown, "6", nil]])
  end

  it "marks the two-point try of an 8-point touchdown with no attempt field" do
    expect(marks(play(1, type: "67", home: 8, scoring: true)).map(&:first)).to eq(%i[touchdown two_point])
  end

  it "reads an unreadable clock and out-of-range numbers as nil" do
    expect(read(summary([play(1, clock: "--", down: 2).tap { |p| p["start"]["distance"] = -1 }])).first)
      .to have_attributes(seconds_remaining: nil, down: 2, distance: nil)
  end

  it "raises SourceChangedError when a number changes type" do
    body = summary([play(1).tap { |p| p["start"]["distance"] = "ten" }])

    expect { read(body) }.to raise_error(SportsIngest::SourceChangedError)
  end

  it "loses only the player name when the scoring text is missing" do
    body = summary([play(1, type: "59", home: 3, scoring: true)])
    body["scoringPlays"] = [{"id" => "91"}]

    expect(read(body).first.marks.map(&:to_h)).to eq([{kind: :field_goal, team_id: "6", player: nil}])
  end

  describe "real plays, trimmed from finished games" do
    let(:games) { JSON.parse(File.read(File.expand_path("../../fixtures/nfl/plays.json", __dir__), encoding: "UTF-8")) }

    def found(game_id)
      client = instance_double(SportsIngest::NFL::Client, get_json: games.fetch(game_id))
      SportsIngest::NFL.plays(game_id, client: client)
    end

    it "marks a two-point try and an interception, and nothing on an overturned catch" do
      plays = found("401873126")

      expect(plays.flat_map(&:marks).map { |m| [m.kind, m.player] })
        .to include([:interception, "D.Thieneman"], [:two_point, "Josh Allen"])
      expect(plays.select { |p| p.text.include?("REVERSED. ") }.flat_map(&:marks)).to eq([])
    end

    it "marks a fumble recovery, and a punt the kicking team got back" do
      expect(found("401873128").flat_map(&:marks).select { |m| m.kind == :fumble_recovery }.map { |m| [m.team_id, m.player] })
        .to eq([["33", "M.Starks"], ["33", "J.Cuevas"]])
    end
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
