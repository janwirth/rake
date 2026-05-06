import escape_arena/geometry
import escape_arena/types.{type Cell, Cell}
import gleam/crypto
import gleam/float
import gleam/int
import gleam/list
import gleam/order

/// Minimum Euclidean distance from a player's **spawn** to their extraction cell.
const min_spawn_separation: Float = 70.0

fn far_from_spawn(cell: Cell, spawn: Cell) -> Bool {
  case float.compare(geometry.euclidean(cell, spawn), min_spawn_separation) {
    order.Lt -> False
    _ -> True
  }
}

fn random_positive_int() -> Int {
  let b = crypto.strong_random_bytes(4)
  case b {
    <<a, b, c, d>> ->
      a * 16_777_216 + b * 65_536 + c * 256 + d
    _ -> 0
  }
}

fn nth_cell(cells: List(Cell), ix: Int) -> Result(Cell, Nil) {
  case cells {
    [] -> Error(Nil)
    [c, ..rest] ->
      case ix == 0 {
        True -> Ok(c)
        False -> nth_cell(rest, ix - 1)
      }
  }
}

fn collect_candidates_for_player(
  width: Int,
  height: Int,
  spawn: Cell,
) -> List(Cell) {
  int.range(from: 0, to: width, with: [], run: fn(acc, x) {
    int.range(from: 0, to: height, with: acc, run: fn(acc2, y) {
      let cell = Cell(x:, y:)
      case far_from_spawn(cell, spawn) {
        True -> [cell, ..acc2]
        False -> acc2
      }
    })
  })
  |> list.reverse
}

/// Random cell at least `min_spawn_separation` Euclidean units from `spawn`.
pub fn choose_extraction_for_player(
  width: Int,
  height: Int,
  spawn: Cell,
) -> Cell {
  let candidates = collect_candidates_for_player(width, height, spawn)
  case list.length(candidates) {
    0 -> Cell(x: width / 2, y: height / 2)
    len -> {
      let u = random_positive_int()
      let assert Ok(ix) = int.modulo(u, len)
      let assert Ok(c) = nth_cell(candidates, ix)
      c
    }
  }
}
