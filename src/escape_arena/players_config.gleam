import escape_arena/types.{
  type AgentClass, type PlayerId, type RosterEntry, PlayerId, RosterEntry,
  Assassin, Scout, Tank,
}
import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/string
import simplifile

/// Roster size and valid numeric ids are `0`..`max_players - 1`.
const max_players: Int = 5

const config_file: String = "players.json"

fn player_row_decoder() -> decode.Decoder(#(Int, String, String, Int)) {
  use id <- decode.field("id", decode.int)
  use class <- decode.field("class", decode.string)
  use name <- decode.field("name", decode.string)
  use threshold <- decode.field("exit_resource_threshold", decode.int)
  decode.success(#(id, class, name, threshold))
}

fn root_decoder() -> decode.Decoder(List(#(Int, String, String, Int))) {
  use rows <- decode.field("players", decode.list(player_row_decoder()))
  decode.success(rows)
}

fn parse_class(name: String) -> Result(AgentClass, Nil) {
  case string.uppercase(name) {
    "SCOUT" -> Ok(Scout)
    "TANK" -> Ok(Tank)
    "ASSASSIN" -> Ok(Assassin)
    _ -> Error(Nil)
  }
}

fn roster_unique(roster: List(RosterEntry)) -> Bool {
  let ids = list.map(roster, fn(r) { r.id })
  list.length(ids) == unique_id_count(ids)
}

fn unique_id_count(ids: List(PlayerId)) -> Int {
  list.fold(ids, [], fn(acc, id) {
    case list.any(acc, fn(i) { i == id }) {
      True -> acc
      False -> [id, ..acc]
    }
  })
  |> list.length
}

fn rows_to_roster(rows: List(#(Int, String, String, Int))) -> Result(List(RosterEntry), Nil) {
  let n = list.length(rows)
  case n > max_players || n < 1 {
    True -> Error(Nil)
    False ->
      case list.try_map(rows, fn(row) {
        let #(raw_id, class_name, display_name, threshold) = row
        case raw_id < 0 || raw_id >= max_players || threshold < 0 {
          True -> Error(Nil)
          False ->
            case parse_class(class_name) {
              Ok(cls) ->
                Ok(
                  RosterEntry(
                    id: PlayerId(raw_id),
                    class: cls,
                    display_name:,
                    exit_resource_threshold: threshold,
                  ),
                )
              Error(_) -> Error(Nil)
            }
        }
      }) {
        Error(_) -> Error(Nil)
        Ok(roster) ->
          case roster_unique(roster) {
            True -> Ok(roster)
            False -> Error(Nil)
          }
      }
  }
}

/// Loads `players.json` from the current working directory, or falls back.
pub fn load_roster() -> List(RosterEntry) {
  case simplifile.read(config_file) {
    Ok(text) ->
      case json.parse(text, root_decoder()) {
        Ok(rows) ->
          case rows_to_roster(rows) {
            Ok(r) -> r
            Error(_) -> default_roster()
          }
        Error(_) -> default_roster()
      }
    Error(_) -> default_roster()
  }
}

fn default_roster() -> List(RosterEntry) {
  [
    RosterEntry(
      id: PlayerId(0),
      class: Scout,
      display_name: "Vesper Kline",
      exit_resource_threshold: 52,
    ),
    RosterEntry(
      id: PlayerId(1),
      class: Tank,
      display_name: "Bruno Morrow",
      exit_resource_threshold: 33,
    ),
    RosterEntry(
      id: PlayerId(2),
      class: Assassin,
      display_name: "Nyx Calder",
      exit_resource_threshold: 39,
    ),
    RosterEntry(
      id: PlayerId(3),
      class: Scout,
      display_name: "Juno Wex",
      exit_resource_threshold: 46,
    ),
  ]
}
