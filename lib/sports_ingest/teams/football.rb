# frozen_string_literal: true

module SportsIngest
  module Teams
    # The football team table: one row per current NFL team, read by {Teams} (ADR 0167).
    #
    # +id+, +tri_code+, names and colors are ESPN's, checked on 2026-12-23; the divisions and
    # +codes+ are nflverse's. Denver's two colors are swapped, because ESPN lists navy first and
    # the team is known by its orange. When a team relocates or is renamed, edit its row.
    module Football
      # Rows for {Team.from_h}, without +sport+.
      ROWS = [
        {id: "22", tri_code: "ARI", name: "Arizona Cardinals", place_name: "Arizona", common_name: "Cardinals", conference: "NFC", division: "NFC West", colors: {primary: "#A40227", secondary: "#FFFFFF"}, codes: {nflverse: ["ARI"]}},
        {id: "1", tri_code: "ATL", name: "Atlanta Falcons", place_name: "Atlanta", common_name: "Falcons", conference: "NFC", division: "NFC South", colors: {primary: "#A71930", secondary: "#000000"}, codes: {nflverse: ["ATL"]}},
        {id: "33", tri_code: "BAL", name: "Baltimore Ravens", place_name: "Baltimore", common_name: "Ravens", conference: "AFC", division: "AFC North", colors: {primary: "#29126F", secondary: "#000000"}, codes: {nflverse: ["BAL"]}},
        {id: "2", tri_code: "BUF", name: "Buffalo Bills", place_name: "Buffalo", common_name: "Bills", conference: "AFC", division: "AFC East", colors: {primary: "#00338D", secondary: "#D50A0A"}, codes: {nflverse: ["BUF"]}},
        {id: "29", tri_code: "CAR", name: "Carolina Panthers", place_name: "Carolina", common_name: "Panthers", conference: "NFC", division: "NFC South", colors: {primary: "#0085CA", secondary: "#000000"}, codes: {nflverse: ["CAR"]}},
        {id: "3", tri_code: "CHI", name: "Chicago Bears", place_name: "Chicago", common_name: "Bears", conference: "NFC", division: "NFC North", colors: {primary: "#0B1C3A", secondary: "#E64100"}, codes: {nflverse: ["CHI"]}},
        {id: "4", tri_code: "CIN", name: "Cincinnati Bengals", place_name: "Cincinnati", common_name: "Bengals", conference: "AFC", division: "AFC North", colors: {primary: "#FB4F14", secondary: "#000000"}, codes: {nflverse: ["CIN"]}},
        {id: "5", tri_code: "CLE", name: "Cleveland Browns", place_name: "Cleveland", common_name: "Browns", conference: "AFC", division: "AFC North", colors: {primary: "#472A08", secondary: "#FF3C00"}, codes: {nflverse: ["CLE"]}},
        {id: "6", tri_code: "DAL", name: "Dallas Cowboys", place_name: "Dallas", common_name: "Cowboys", conference: "NFC", division: "NFC East", colors: {primary: "#002A5C", secondary: "#B0B7BC"}, codes: {nflverse: ["DAL"]}},
        {id: "7", tri_code: "DEN", name: "Denver Broncos", place_name: "Denver", common_name: "Broncos", conference: "AFC", division: "AFC West", colors: {primary: "#FC4C02", secondary: "#0A2343"}, codes: {nflverse: ["DEN"]}},
        {id: "8", tri_code: "DET", name: "Detroit Lions", place_name: "Detroit", common_name: "Lions", conference: "NFC", division: "NFC North", colors: {primary: "#0076B6", secondary: "#BBBBBB"}, codes: {nflverse: ["DET"]}},
        {id: "9", tri_code: "GB", name: "Green Bay Packers", place_name: "Green Bay", common_name: "Packers", conference: "NFC", division: "NFC North", colors: {primary: "#204E32", secondary: "#FFB612"}, codes: {nflverse: ["GB"]}},
        {id: "34", tri_code: "HOU", name: "Houston Texans", place_name: "Houston", common_name: "Texans", conference: "AFC", division: "AFC South", colors: {primary: "#021018", secondary: "#EB0028"}, codes: {nflverse: ["HOU"]}},
        {id: "11", tri_code: "IND", name: "Indianapolis Colts", place_name: "Indianapolis", common_name: "Colts", conference: "AFC", division: "AFC South", colors: {primary: "#003B75", secondary: "#FFFFFF"}, codes: {nflverse: ["IND"]}},
        {id: "30", tri_code: "JAX", name: "Jacksonville Jaguars", place_name: "Jacksonville", common_name: "Jaguars", conference: "AFC", division: "AFC South", colors: {primary: "#007487", secondary: "#D7A22A"}, codes: {nflverse: ["JAX"]}},
        {id: "12", tri_code: "KC", name: "Kansas City Chiefs", place_name: "Kansas City", common_name: "Chiefs", conference: "AFC", division: "AFC West", colors: {primary: "#E31837", secondary: "#FFB612"}, codes: {nflverse: ["KC"]}},
        {id: "24", tri_code: "LAC", name: "Los Angeles Chargers", place_name: "Los Angeles", common_name: "Chargers", conference: "AFC", division: "AFC West", colors: {primary: "#0080C6", secondary: "#FFC20E"}, codes: {nflverse: ["LAC"]}},
        {id: "14", tri_code: "LAR", name: "Los Angeles Rams", place_name: "Los Angeles", common_name: "Rams", conference: "NFC", division: "NFC West", colors: {primary: "#003594", secondary: "#FFD100"}, codes: {nflverse: ["LA", "LAR"]}},
        {id: "13", tri_code: "LV", name: "Las Vegas Raiders", place_name: "Las Vegas", common_name: "Raiders", conference: "AFC", division: "AFC West", colors: {primary: "#000000", secondary: "#A5ACAF"}, codes: {nflverse: ["LV"]}},
        {id: "15", tri_code: "MIA", name: "Miami Dolphins", place_name: "Miami", common_name: "Dolphins", conference: "AFC", division: "AFC East", colors: {primary: "#008E97", secondary: "#FC4C02"}, codes: {nflverse: ["MIA"]}},
        {id: "16", tri_code: "MIN", name: "Minnesota Vikings", place_name: "Minnesota", common_name: "Vikings", conference: "NFC", division: "NFC North", colors: {primary: "#4F2683", secondary: "#FFC62F"}, codes: {nflverse: ["MIN"]}},
        {id: "17", tri_code: "NE", name: "New England Patriots", place_name: "New England", common_name: "Patriots", conference: "AFC", division: "AFC East", colors: {primary: "#002A5C", secondary: "#C60C30"}, codes: {nflverse: ["NE"]}},
        {id: "18", tri_code: "NO", name: "New Orleans Saints", place_name: "New Orleans", common_name: "Saints", conference: "NFC", division: "NFC South", colors: {primary: "#D3BC8D", secondary: "#000000"}, codes: {nflverse: ["NO"]}},
        {id: "19", tri_code: "NYG", name: "New York Giants", place_name: "New York", common_name: "Giants", conference: "NFC", division: "NFC East", colors: {primary: "#003C7F", secondary: "#C9243F"}, codes: {nflverse: ["NYG"]}},
        {id: "20", tri_code: "NYJ", name: "New York Jets", place_name: "New York", common_name: "Jets", conference: "AFC", division: "AFC East", colors: {primary: "#115740", secondary: "#FFFFFF"}, codes: {nflverse: ["NYJ"]}},
        {id: "21", tri_code: "PHI", name: "Philadelphia Eagles", place_name: "Philadelphia", common_name: "Eagles", conference: "NFC", division: "NFC East", colors: {primary: "#06424D", secondary: "#000000"}, codes: {nflverse: ["PHI"]}},
        {id: "23", tri_code: "PIT", name: "Pittsburgh Steelers", place_name: "Pittsburgh", common_name: "Steelers", conference: "AFC", division: "AFC North", colors: {primary: "#000000", secondary: "#FFB612"}, codes: {nflverse: ["PIT"]}},
        {id: "26", tri_code: "SEA", name: "Seattle Seahawks", place_name: "Seattle", common_name: "Seahawks", conference: "NFC", division: "NFC West", colors: {primary: "#002A5C", secondary: "#69BE28"}, codes: {nflverse: ["SEA"]}},
        {id: "25", tri_code: "SF", name: "San Francisco 49ers", place_name: "San Francisco", common_name: "49ers", conference: "NFC", division: "NFC West", colors: {primary: "#AA0000", secondary: "#B3995D"}, codes: {nflverse: ["SF"]}},
        {id: "27", tri_code: "TB", name: "Tampa Bay Buccaneers", place_name: "Tampa Bay", common_name: "Buccaneers", conference: "NFC", division: "NFC South", colors: {primary: "#BD1C36", secondary: "#3E3A35"}, codes: {nflverse: ["TB"]}},
        {id: "10", tri_code: "TEN", name: "Tennessee Titans", place_name: "Tennessee", common_name: "Titans", conference: "AFC", division: "AFC South", colors: {primary: "#4495D2", secondary: "#001532"}, codes: {nflverse: ["TEN"]}},
        {id: "28", tri_code: "WSH", name: "Washington Commanders", place_name: "Washington", common_name: "Commanders", conference: "NFC", division: "NFC East", colors: {primary: "#5A1414", secondary: "#FFB612"}, codes: {nflverse: ["WAS"]}}
      ].freeze
    end
  end
end
