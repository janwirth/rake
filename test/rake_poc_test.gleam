import escape_arena/geometry
import escape_arena/types.{Cell, E, N, W}
import gleeunit

pub fn main() -> Nil {
  gleeunit.main()
}

pub fn floored_range_test() {
  let d = geometry.euclidean(Cell(0, 0), Cell(3, 4))
  assert geometry.floored_distance_le(d, 5) == True
  assert geometry.floored_distance_le(d, 4) == False
}

pub fn sector_forward_e_world_n_is_w_test() {
  assert geometry.sector_goal_relative(E, N) == W
}
