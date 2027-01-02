# frozen_string_literal: true

require "csv"
require "date"

# The daily live check of the NHL endpoints the gem reads (#145). It makes one small request per
# endpoint through the gem's own {SportsIngest::NHL::Client}, so a change in the request shape the
# NHL accepts fails here before it fails a consumer. Offline CI never sees the NHL change (ADR 0013).
#
# Past games, players and seasons are pinned so the check doesn't depend on the schedule: they
# always exist, and a fixed request makes a new failure mean the NHL changed.
module LiveCheck
  # A season that always exists, so the stats tables answer on any day of the year.
  SEASON_ID = 20242025

  # A regular-season game from that season, and a player who played in it.
  GAME_ID = 2024020001
  PLAYER_ID = 8478402

  # One endpoint and what its answer must hold.
  #
  # @!attribute name [String] the endpoint as the gem calls it, for the report
  # @!attribute host [Symbol] +:web+ or +:stats+
  # @!attribute path [String] the path after the base URL
  # @!attribute rows [Array<String>] keys leading to the list or object checked (empty means the payload)
  # @!attribute keys [Array<String>] keys the first row (or the object) must have
  Check = Struct.new(:name, :host, :path, :rows, :keys)

  # What one check came to.
  Result = Struct.new(:check, :ok, :status, :detail)

  CHECKS = [
    Check.new(name: "schedule", host: :web, path: "schedule/2024-10-08", rows: ["gameWeek"], keys: %w[date games]),
    Check.new(name: "club-schedule", host: :web, path: "club-schedule/TOR/week/2024-10-08",
      rows: ["games"], keys: %w[id gameDate homeTeam awayTeam]),
    Check.new(name: "score", host: :web, path: "score/2024-10-08", rows: ["games"],
      keys: %w[id gameState homeTeam awayTeam]),
    Check.new(name: "standings", host: :web, path: "standings/2024-10-08", rows: ["standings"],
      keys: %w[teamAbbrev points divisionName conferenceName]),
    Check.new(name: "play-by-play", host: :web, path: "gamecenter/#{GAME_ID}/play-by-play", rows: ["plays"],
      keys: %w[typeDescKey periodDescriptor timeInPeriod]),
    Check.new(name: "right-rail", host: :web, path: "gamecenter/#{GAME_ID}/right-rail", rows: ["teamGameStats"],
      keys: %w[category homeValue awayValue]),
    Check.new(name: "roster", host: :web, path: "roster/TOR/#{SEASON_ID}", rows: ["forwards"],
      keys: %w[id firstName lastName positionCode]),
    Check.new(name: "roster defensemen", host: :web, path: "roster/TOR/#{SEASON_ID}", rows: ["defensemen"],
      keys: %w[id firstName lastName positionCode]),
    Check.new(name: "roster goalies", host: :web, path: "roster/TOR/#{SEASON_ID}", rows: ["goalies"],
      keys: %w[id firstName lastName positionCode]),
    Check.new(name: "player landing", host: :web, path: "player/#{PLAYER_ID}/landing", rows: [],
      keys: %w[playerId firstName lastName position]),
    Check.new(name: "player game log", host: :web, path: "player/#{PLAYER_ID}/game-log/#{SEASON_ID}/2",
      rows: ["gameLog"], keys: %w[gameId gameDate goals assists]),
    Check.new(name: "stats team", host: :stats, path: "team", rows: ["data"], keys: %w[id triCode fullName]),
    Check.new(name: "stats skater/summary", host: :stats, path: "skater/summary", rows: ["data"],
      keys: %w[playerId skaterFullName gamesPlayed points]),
    Check.new(name: "stats skater/realtime", host: :stats, path: "skater/realtime", rows: ["data"],
      keys: %w[playerId hits blockedShots giveaways takeaways]),
    Check.new(name: "stats goalie/summary", host: :stats, path: "goalie/summary", rows: ["data"],
      keys: %w[playerId goalieFullName gamesPlayed savePct])
  ].freeze

  # The header row of each nflverse file the gem reads, from a season that always exists (#155). Its
  # +keys+ are the columns the reader needs, so a renamed one shows up here.
  def self.nflverse_checks
    {
      "players/players.csv" => SportsIngest::Nflverse::Players::REQUIRED | SportsIngest::Nflverse::IdMap::REQUIRED,
      "rosters/roster_2025.csv" => SportsIngest::Nflverse::Rosters::REQUIRED,
      "stats_player/stats_player_week_2025.csv" => SportsIngest::Nflverse::PlayerStats::WEEKLY_REQUIRED,
      "stats_player/stats_player_reg_2025.csv" => SportsIngest::Nflverse::PlayerStats::SEASON_REQUIRED
    }.map { |path, columns| Check.new(name: "nflverse #{File.basename(path, ".csv")}", host: :nflverse, path: path, rows: [], keys: columns) }
  end

  # Runs every check.
  #
  # @param client [SportsIngest::NHL::Client] a client whose requests aren't cached
  # @param checks [Array<Check>] what to check
  # @return [Array<Result>] one per check, in order
  def self.run(client, checks: CHECKS)
    checks.map { |check| run_one(client, check) }
  end

  # @param client [SportsIngest::NHL::Client] see {run}
  # @param check [Check] the endpoint to check
  # @return [Result]
  def self.run_one(client, check)
    payload = fetch(client, check)
    row = check.rows.reduce(payload) { |node, key| node.is_a?(Hash) ? node[key] : nil }
    row = row.first if row.is_a?(Array)
    missing = row.is_a?(Hash) ? check.keys - row.keys : check.keys
    return Result.new(check: check, ok: true, status: 200, detail: "ok") if missing.empty? && !row.nil?

    where = check.rows.empty? ? "the answer" : check.rows.join(".")
    detail = row.is_a?(Hash) ? "missing fields: #{missing.join(", ")}" : "no #{where} object in the answer (got #{row.class})"
    Result.new(check: check, ok: false, status: 200, detail: detail)
  rescue SportsIngest::HTTPError => e
    Result.new(check: check, ok: false, status: e.status, detail: e.message)
  rescue SportsIngest::NotFound => e
    Result.new(check: check, ok: false, status: 404, detail: "NotFound: #{e.message}")
  rescue SportsIngest::AuthError => e
    Result.new(check: check, ok: false, status: 403, detail: "AuthError: #{e.message}")
  rescue SportsIngest::Error => e
    Result.new(check: check, ok: false, status: nil, detail: "#{e.class.name.split("::").last}: #{e.message}")
  end

  # @param client [SportsIngest::NHL::Client] see {run}
  # @param check [Check] the endpoint to fetch
  # @return [Hash, Array] the parsed JSON
  def self.fetch(client, check)
    return header_of(client, check.path) if check.host == :nflverse
    return client.get_json(check.path) if check.host == :web
    return client.stats_json(check.path, params: {limit: 1}) if check.path == "team"

    client.stats_json(check.path, params: client.season_params(season_id: SEASON_ID, game_type_code: 2, limit: 1))
  end

  # @param client [#get] an HTTP client
  # @param path [String] a release file, as +tag/name.csv+
  # @return [Hash{String => nil}] the file's column names, as keys
  def self.header_of(client, path)
    body = client.get("#{SportsIngest::Nflverse::ReleaseDownloader::BASE_URL}/#{path}").body
    line = body.dup.force_encoding(Encoding::UTF_8).delete_prefix("\uFEFF").lines.first.to_s
    CSV.parse_line(line).to_a.to_h { |column| [column, nil] }
  end

  # A Markdown report for the +live-check+ issue.
  #
  # @param results [Array<Result>] from {run}
  # @return [String] a table of the failures, or a line saying all passed
  def self.report(results)
    failed = results.reject(&:ok)
    return "All #{results.size} endpoints answered with the expected fields." if failed.empty?

    rows = failed.map do |r|
      "| `#{r.check.name}` | `#{r.check.path}` | #{r.status || "no response"} | #{r.detail.to_s.tr("|\n", "  ")[0, 300]} |"
    end
    ["#{failed.size} of #{results.size} endpoints failed.", "",
      "| Endpoint | Path | Status | Error |", "|---|---|---|---|", *rows].join("\n")
  end
end
