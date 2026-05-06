import escape_arena/geometry
import escape_arena/types.{
  type AgentAction, type AgentSensorFrame, type AttackIntent, type Cell,
  type DecisionState, type Dir8, type MoveIntent, type PlayerId,
  type SensorContact, type WorldSnapshot, AgentAction, Assassin, DecisionState,
  NoAttack, Scout, Stay, Step, Tank, Target,
}
import gleam/float
import gleam/int
import gleam/list
import gleam/order

fn naive_attack(targets: List(PlayerId)) -> AttackIntent {
  case targets {
    [] -> NoAttack
    [t, ..] -> Target(t)
  }
}

fn scout_attack(frame: AgentSensorFrame) -> AttackIntent {
  case frame.valid_attack_targets {
    [] -> NoAttack
    [t, ..] ->
      case frame.incoming {
        [] -> NoAttack
        _ -> Target(t)
      }
  }
}

fn compare_moves_toward(
  goal: Cell,
  from: Cell,
  a: Dir8,
  b: Dir8,
) -> order.Order {
  let da = geometry.euclidean(geometry.step_cell(from, a), goal)
  let db = geometry.euclidean(geometry.step_cell(from, b), goal)
  case float.compare(da, db) {
    order.Lt -> order.Lt
    order.Gt -> order.Gt
    order.Eq ->
      int.compare(geometry.dir8_index(a), geometry.dir8_index(b))
  }
}

fn move_toward_goal(frame: AgentSensorFrame, goal: Cell) -> MoveIntent {
  case frame.valid_moves {
    [] -> Stay
    [d, ..rest] -> {
      let winner =
        list.fold(rest, d, fn(best, cand) {
          case compare_moves_toward(goal, frame.cell, cand, best) {
            order.Lt -> cand
            _ -> best
          }
        })
      Step(winner)
    }
  }
}

fn min_dist_to_contacts(cell: Cell, contacts: List(SensorContact)) -> Float {
  case contacts {
    [] -> 999_999.0
    [c, ..rest] -> {
      let d0 = geometry.euclidean(cell, c.cell)
      list.fold(rest, d0, fn(acc, ct) {
        let d = geometry.euclidean(cell, ct.cell)
        case float.compare(d, acc) {
          order.Lt -> d
          _ -> acc
        }
      })
    }
  }
}

fn move_avoidant(frame: AgentSensorFrame, goal: Cell) -> MoveIntent {
  case frame.visible_enemies {
    [] -> move_toward_goal(frame, goal)
    foes -> {
      case frame.valid_moves {
        [] -> Stay
        [d, ..rest] -> {
          let score_dir = fn(dir: Dir8) {
            let nc = geometry.step_cell(frame.cell, dir)
            min_dist_to_contacts(nc, foes)
          }
          let winner =
            list.fold(rest, d, fn(best, cand) {
              let sb = score_dir(best)
              let sc = score_dir(cand)
              case float.compare(sc, sb) {
                order.Gt -> cand
                order.Lt -> best
                order.Eq ->
                  case compare_moves_toward(goal, frame.cell, cand, best) {
                    order.Lt -> cand
                    _ -> best
                  }
              }
            })
          Step(winner)
        }
      }
    }
  }
}

fn nearest_enemy_cell(frame: AgentSensorFrame) -> Result(Cell, Nil) {
  case frame.visible_enemies {
    [] -> Error(Nil)
    [v, ..rest] -> {
      let best =
        list.fold(rest, v, fn(a, b) {
          case float.compare(a.distance, b.distance) {
            order.Lt -> a
            order.Gt -> b
            order.Eq -> a
          }
        })
      Ok(best.cell)
    }
  }
}

fn move_aggressive(frame: AgentSensorFrame, goal: Cell) -> MoveIntent {
  case frame.valid_attack_targets {
    [_t, ..] -> Stay
    _ ->
      case nearest_enemy_cell(frame) {
        Ok(c) -> move_toward_goal(frame, c)
        Error(_) -> move_toward_goal(frame, goal)
      }
  }
}

fn class_move(frame: AgentSensorFrame, goal: Cell) -> MoveIntent {
  case frame.agent_class {
    Scout -> move_avoidant(frame, goal)
    Tank -> move_toward_goal(frame, goal)
    Assassin -> move_aggressive(frame, goal)
  }
}

fn class_attack(frame: AgentSensorFrame) -> AttackIntent {
  case frame.agent_class {
    Scout -> scout_attack(frame)
    Tank -> naive_attack(frame.valid_attack_targets)
    Assassin -> naive_attack(frame.valid_attack_targets)
  }
}

fn naive_action(
  frame: AgentSensorFrame,
  goal: Cell,
  escaped: List(PlayerId),
) -> AgentAction {
  case list.contains(escaped, frame.self) || frame.hp <= 0 {
    True -> AgentAction(move: Stay, attack: NoAttack)
    False -> {
      let atk = class_attack(frame)
      let move = case atk {
        Target(_) -> Stay
        NoAttack -> class_move(frame, goal)
      }
      AgentAction(move:, attack: atk)
    }
  }
}

fn goal_cell_for_agent(
  snapshot: WorldSnapshot,
  id: PlayerId,
  frame: AgentSensorFrame,
) -> Cell {
  case list.find(snapshot.extractions, fn(p) { p.0 == id }) {
    Ok(#(_, c)) -> c
    Error(Nil) ->
      case list.find(snapshot.anchors, fn(p) { p.0 == id }) {
        Ok(#(_, c)) -> c
        Error(Nil) -> frame.cell
      }
  }
}

/// Class-shaped policy: Scouts flee, Tanks grind toward exit, Assassins hunt.
pub fn decisions_from_frames(
  snapshot: WorldSnapshot,
  escaped: List(PlayerId),
  frames: List(#(PlayerId, AgentSensorFrame)),
) -> DecisionState {
  DecisionState(
    by_agent: list.map(frames, fn(pair) {
      let #(id, frame) = pair
      let goal = goal_cell_for_agent(snapshot, id, frame)
      #(id, naive_action(frame, goal, escaped))
    }),
  )
}
