import escape_arena/geometry
import escape_arena/types.{type Cell, type Dir8, Cell, E, N, NE, NW, S, SE, SW, W}
import gleeunit

pub fn main() -> Nil {
  gleeunit.main()
}

pub fn floored_range_test() {
  let d = geometry.euclidean(Cell(0, 0), Cell(3, 4))
  assert geometry.floored_distance_le(d, 5) == True
  assert geometry.floored_distance_le(d, 4) == False
}

pub fn sector_axis_e_world_n_is_w_test() {
  assert geometry.sector_goal_relative(E, N) == W
}

pub fn dir8_uses_true_bearing_not_cardinal_bias_test() {
  assert geometry.dir8_between(Cell(0, 0), Cell(4, -3)) == NE
}

fn world_bearing(own_cell: Cell, other_cell: Cell) -> Dir8 {
  geometry.dir8_between(own_cell, other_cell)
}

pub fn dir8_same_row_must_be_e_or_w_not_diagonal_test() {
  let own = Cell(30, 50)
  let east_of = Cell(70, 50)
  let west_of = Cell(10, 50)
  assert world_bearing(own, east_of) == E
  assert world_bearing(own, west_of) == W
  assert world_bearing(east_of, own) == W
  assert world_bearing(west_of, own) == E
}

pub fn dir8_same_column_must_be_n_or_s_not_diagonal_test() {
  let own = Cell(50, 40)
  let south_of = Cell(50, 70)
  let north_of = Cell(50, 15)
  assert world_bearing(own, south_of) == S
  assert world_bearing(own, north_of) == N
  assert world_bearing(south_of, own) == N
  assert world_bearing(north_of, own) == S
}

pub fn dir8_cardinals_various_offsets_test() {
  assert world_bearing(Cell(5, 5), Cell(105, 5)) == E
  assert world_bearing(Cell(105, 5), Cell(5, 5)) == W
  assert world_bearing(Cell(20, 90), Cell(20, 0)) == N
  assert world_bearing(Cell(20, 0), Cell(20, 90)) == S
}

pub fn dir8_diagonals_from_origin_test() {
  assert world_bearing(Cell(0, 0), Cell(10, -10)) == NE
  assert world_bearing(Cell(0, 0), Cell(10, 10)) == SE
  assert world_bearing(Cell(0, 0), Cell(-10, -10)) == NW
  assert world_bearing(Cell(0, 0), Cell(-10, 10)) == SW
}

pub fn dir8_diagonals_equal_abs_dx_dy_test() {
  assert world_bearing(Cell(100, 100), Cell(106, 94)) == NE
  assert world_bearing(Cell(100, 100), Cell(106, 106)) == SE
}

/// Same-row pawns: map bearings are mutual E/W (what sensors now show as `map_bearing`).
pub fn same_row_mutual_map_bearing_test() {
  let p2 = Cell(36, 63)
  let p3 = Cell(63, 63)
  assert world_bearing(p2, p3) == E
  assert world_bearing(p3, p2) == W
}
