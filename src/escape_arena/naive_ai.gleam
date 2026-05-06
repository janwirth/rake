import escape_arena/geometry
import escape_arena/types.{
  type AgentAction, type AgentSensorFrame, type AttackIntent, type Cell,
  type DecisionState, type Dir8, type MoveIntent, type PlayerId,
  type WorldSnapshot, AgentAction, DecisionState, NoAttack, Stay, Step,
  Target,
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

fn naive_action(
  frame: AgentSensorFrame,
  goal: Cell,
  escaped: List(PlayerId),
) -> AgentAction {
  case list.contains(escaped, frame.self) || frame.hp <= 0 {
    True -> AgentAction(move: Stay, attack: NoAttack)
    False -> {
      let move = move_toward_goal(frame, goal)
      let attack = naive_attack(frame.valid_attack_targets)
      AgentAction(move:, attack:)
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

/// Greedy policy: move toward **this agent's** extraction cell, attack first
/// valid target when applicable.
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
