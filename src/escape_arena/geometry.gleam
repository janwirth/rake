import escape_arena/arena_config as arena
import escape_arena/types.{
  type Cell, type Dir8, type PlayerId, Cell, E, N, NE, NW, PlayerId as Pid, S,
  SE, SW, W,
}
import gleam/float
import gleam/int
import gleam/list
import gleam/order

pub fn compare_player_id(a: PlayerId, b: PlayerId) -> order.Order {
  let Pid(ai) = a
  let Pid(bi) = b
  int.compare(ai, bi)
}

pub fn id_int(id: PlayerId) -> Int {
  let Pid(i) = id
  i
}

pub fn euclidean(a: Cell, b: Cell) -> Float {
  let dx = int.to_float(a.x - b.x)
  let dy = int.to_float(a.y - b.y)
  let assert Ok(root) = float.square_root(dx *. dx +. dy *. dy)
  root
}

pub fn floored_distance_le(d: Float, max: Int) -> Bool {
  float.floor(d) <=. int.to_float(max)
}

/// Cells with `floor(euclidean(origin,·)) ≤ radius` that share an edge with
/// either the map border or a cell outside that set (outline of the threshold
/// region).
pub fn range_boundary_cells(origin: Cell, radius: Int) -> List(Cell) {
  let lo_x = int.max(0, origin.x - radius)
  let hi_x = int.min(arena.width - 1, origin.x + radius)
  let lo_y = int.max(0, origin.y - radius)
  let hi_y = int.min(arena.height - 1, origin.y + radius)
  int.range(from: lo_x, to: hi_x + 1, with: [], run: fn(acc, x) {
    int.range(from: lo_y, to: hi_y + 1, with: acc, run: fn(acc2, y) {
      let c = Cell(x, y)
      case range_region_boundary_cell(origin, c, radius) {
        True -> [c, ..acc2]
        False -> acc2
      }
    })
  })
}

fn in_floored_disk(origin: Cell, cell: Cell, radius: Int) -> Bool {
  floored_distance_le(euclidean(origin, cell), radius)
}

fn cardinal_step(c: Cell, dx: Int, dy: Int) -> Cell {
  Cell(x: c.x + dx, y: c.y + dy)
}

fn range_region_boundary_cell(origin: Cell, cell: Cell, radius: Int) -> Bool {
  case in_floored_disk(origin, cell, radius) {
    False -> False
    True ->
      list.any(
        [#(1, 0), #(-1, 0), #(0, 1), #(0, -1)],
        fn(pair) {
          let #(dx, dy) = pair
          let nbor = cardinal_step(cell, dx, dy)
          case in_bounds_cell(nbor) {
            False -> True
            True -> !in_floored_disk(origin, nbor, radius)
          }
        },
      )
  }
}

pub fn dir8_index(d: Dir8) -> Int {
  case d {
    N -> 0
    NE -> 1
    E -> 2
    SE -> 3
    S -> 4
    SW -> 5
    W -> 6
    NW -> 7
  }
}

pub fn index_dir8(i: Int) -> Dir8 {
  case i {
    0 -> N
    1 -> NE
    2 -> E
    3 -> SE
    4 -> S
    5 -> SW
    6 -> W
    _ -> NW
  }
}

pub fn sector_goal_relative(forward: Dir8, world_toward: Dir8) -> Dir8 {
  let f = dir8_index(forward)
  let w = dir8_index(world_toward)
  let assert Ok(r) = int.modulo(w - f + 8, 8)
  index_dir8(r)
}

/// 1/sqrt(2); unit vectors for diagonal Dir8.
const inv_sqrt2: Float = 0.7071067811865476

fn dir8_unit_xy(d: Dir8) -> #(Float, Float) {
  case d {
    N -> #(0.0, -1.0)
    NE -> #(inv_sqrt2, 0.0 -. inv_sqrt2)
    E -> #(1.0, 0.0)
    SE -> #(inv_sqrt2, inv_sqrt2)
    S -> #(0.0, 1.0)
    SW -> #(0.0 -. inv_sqrt2, inv_sqrt2)
    W -> #(-1.0, 0.0)
    NW -> #(0.0 -. inv_sqrt2, 0.0 -. inv_sqrt2)
  }
}

fn dot_xy(ax: Float, ay: Float, bx: Float, by: Float) -> Float {
  ax *. bx +. ay *. by
}

/// Pick the octant whose axis has the largest dot with `(dx, dy)` (true bearing),
/// with stable tie-break: lower `dir8_index` wins.
fn best_dir8_for_vector(dx: Float, dy: Float) -> Dir8 {
  let dirs = [N, NE, E, SE, S, SW, W, NW]
  let assert Ok(fst) = list.first(dirs)
  list.fold(list.drop(dirs, 1), fst, fn(best, d) {
    let #(bx, by) = dir8_unit_xy(best)
    let #(ux, uy) = dir8_unit_xy(d)
    let db = dot_xy(dx, dy, bx, by)
    let dd = dot_xy(dx, dy, ux, uy)
    case float.compare(dd, db) {
      order.Gt -> d
      order.Lt -> best
      order.Eq ->
        case int.compare(dir8_index(d), dir8_index(best)) {
          order.Lt -> d
          _ -> best
        }
    }
  })
}

pub fn dir8_from_delta(dx: Int, dy: Int) -> Dir8 {
  dir8_between(Cell(0, 0), Cell(dx, dy))
}

pub fn dir8_between(from: Cell, to: Cell) -> Dir8 {
  let dx = int.to_float(to.x - from.x)
  let dy = int.to_float(to.y - from.y)
  case dx == 0.0 && dy == 0.0 {
    True -> N
    False -> best_dir8_for_vector(dx, dy)
  }
}

fn dx_for(d: Dir8) -> Int {
  case d {
    NE | E | SE -> 1
    NW | W | SW -> -1
    N | S -> 0
  }
}

fn dy_for(d: Dir8) -> Int {
  case d {
    N | NE | NW -> -1
    S | SE | SW -> 1
    E | W -> 0
  }
}

pub fn step_cell(cell: Cell, dir: Dir8) -> Cell {
  Cell(x: cell.x + dx_for(dir), y: cell.y + dy_for(dir))
}

pub fn in_bounds_cell(c: Cell) -> Bool {
  c.x >= 0 && c.x < arena.width && c.y >= 0 && c.y < arena.height
}

pub fn valid_moves_from(cell: Cell) -> List(Dir8) {
  list.filter(all_dir8(), fn(d) { in_bounds_cell(step_cell(cell, d)) })
}

fn all_dir8() -> List(Dir8) {
  [N, NE, E, SE, S, SW, W, NW]
}
