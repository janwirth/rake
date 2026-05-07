import escape_arena/class_profile as profile
import escape_arena/geometry
import escape_arena/types.{
  type AgentAction, type AgentSensorFrame, type AttackIntent, type Cell,
  type DecisionState, type Dir8, type MoveIntent, type PlayerId,
  type ResourcePile, type RosterEntry, type SensorContact, type WorldSnapshot,
  AgentAction, Assassin, DecisionState, NoAttack, Scout, Stay, Step, Tank, Target,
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

fn float_abs(x: Float) -> Float {
  case float.compare(x, 0.0) {
    order.Lt -> 0.0 -. x
    _ -> x
  }
}

fn scout_panic_pick(
  from: Cell,
  foes: List(SensorContact),
  goal: Cell,
  best: Dir8,
  cand: Dir8,
) -> Dir8 {
  let sb = min_dist_to_contacts(geometry.step_cell(from, best), foes)
  let sc = min_dist_to_contacts(geometry.step_cell(from, cand), foes)
  case float.compare(sc, sb) {
    order.Gt -> cand
    order.Lt -> best
    order.Eq ->
      case compare_moves_toward(goal, from, cand, best) {
        order.Lt -> cand
        _ -> best
      }
  }
}

fn scout_calm_pick(
  from: Cell,
  foes: List(SensorContact),
  goal: Cell,
  best: Dir8,
  cand: Dir8,
  preferred_spacing: Float,
) -> Dir8 {
  let nb = geometry.step_cell(from, best)
  let nc = geometry.step_cell(from, cand)
  let gb = geometry.euclidean(nb, goal)
  let gc = geometry.euclidean(nc, goal)
  case float.compare(gc, gb) {
    order.Lt -> cand
    order.Gt -> best
    order.Eq -> {
      let mb = min_dist_to_contacts(nb, foes)
      let mc = min_dist_to_contacts(nc, foes)
      let ob = float_abs(mb -. preferred_spacing)
      let oc = float_abs(mc -. preferred_spacing)
      case float.compare(oc, ob) {
        order.Lt -> cand
        order.Gt -> best
        order.Eq ->
          case compare_moves_toward(goal, from, cand, best) {
            order.Lt -> cand
            _ -> best
          }
      }
    }
  }
}

fn move_standoff_with_ranges(
  frame: AgentSensorFrame,
  goal: Cell,
  detection_range: Int,
  attack_range: Int,
) -> MoveIntent {
  case frame.visible_enemies {
    [] -> move_toward_goal(frame, goal)
    foes -> {
      case frame.valid_moves {
        [] -> Stay
        [d, ..rest] -> {
          let min_standoff = int.to_float(detection_range) /. 2.0
          let preferred_spacing = min_standoff +. int.to_float(attack_range)
          let md_now = min_dist_to_contacts(frame.cell, foes)
          let stands_off = fn(dir: Dir8) {
            let nc = geometry.step_cell(frame.cell, dir)
            min_dist_to_contacts(nc, foes) >=. min_standoff
          }
          let safe_moves =
            list.filter([d, ..rest], fn(dir: Dir8) { stands_off(dir) })
          let must_flee =
            md_now <. min_standoff || safe_moves == []
          let #(first, movers) = case must_flee {
            True -> #(d, rest)
            False -> {
              case safe_moves {
                [sa, ..rem] -> #(sa, rem)
                [] -> #(d, rest)
              }
            }
          }
          let winner =
            list.fold(movers, first, fn(best, cand) {
              case must_flee {
                True -> scout_panic_pick(frame.cell, foes, goal, best, cand)
                False ->
                  scout_calm_pick(
                    frame.cell,
                    foes,
                    goal,
                    best,
                    cand,
                    preferred_spacing,
                  )
              }
            })
          Step(winner)
        }
      }
    }
  }
}

fn move_scout(frame: AgentSensorFrame, goal: Cell) -> MoveIntent {
  let scout_stats = profile.stats(Scout)
  move_standoff_with_ranges(
    frame,
    goal,
    scout_stats.detection_range,
    scout_stats.attack_range,
  )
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

fn below_half_hp(frame: AgentSensorFrame) -> Bool {
  frame.max_hp > 0 && frame.hp * 2 < frame.max_hp
}

fn class_move(frame: AgentSensorFrame, goal: Cell) -> MoveIntent {
  case frame.agent_class {
    Scout -> move_scout(frame, goal)
    Tank ->
      case below_half_hp(frame) {
        True ->
          move_standoff_with_ranges(
            frame,
            goal,
            frame.detection_range,
            frame.attack_range,
          )
        False -> move_toward_goal(frame, goal)
      }
    Assassin ->
      case below_half_hp(frame) {
        True -> move_toward_goal(frame, goal)
        False -> move_aggressive(frame, goal)
      }
  }
}

fn class_attack(frame: AgentSensorFrame, goal: Cell) -> AttackIntent {
  case frame.agent_class {
    Scout -> scout_attack(frame)
    Tank ->
      case below_half_hp(frame) {
        True -> NoAttack
        False -> tank_attack(frame, goal)
      }
    Assassin ->
      case below_half_hp(frame) {
        True -> scout_attack(frame)
        False -> naive_attack(frame.valid_attack_targets)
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
      let atk = class_attack(frame, goal)
      let move = case atk {
        Target(_) -> Stay
        NoAttack -> class_move(frame, goal)
      }
      AgentAction(move:, attack: atk)
    }
  }
}

fn nearest_pile_cell(piles: List(ResourcePile), from: Cell) -> Result(Cell, Nil) {
  case piles {
    [] -> Error(Nil)
    [first, ..rest] -> {
      let best_cell = first.cell
      let best_d = geometry.euclidean(from, first.cell)
      Ok(
        list.fold(rest, #(best_cell, best_d), fn(acc, p) {
          let #(bc, bd) = acc
          let d = geometry.euclidean(from, p.cell)
          case float.compare(d, bd) {
            order.Lt -> #(p.cell, d)
            _ -> #(bc, bd)
          }
        }).0,
      )
    }
  }
}

fn nearest_visible_pile_cell(frame: AgentSensorFrame) -> Result(Cell, Nil) {
  case frame.visible_resource_piles {
    [] -> Error(Nil)
    [#(c0, _, d0), ..rest] -> {
      let #(best_cell, _) =
        list.fold(rest, #(c0, d0), fn(acc, t) {
          let #(cell, _, d) = t
          let #(_, bd) = acc
          case float.compare(d, bd) {
            order.Lt -> #(cell, d)
            _ -> acc
          }
        })
      Ok(best_cell)
    }
  }
}

/// Prefer walking (NoAttack) toward `goal` unless we are basically there or a visible foe is closer.
fn tank_attack(frame: AgentSensorFrame, goal: Cell) -> AttackIntent {
  case frame.valid_attack_targets {
    [] -> NoAttack
    targets -> {
      let d_goal = geometry.euclidean(frame.cell, goal)
      let at_goal = case float.compare(d_goal, 1.5) {
        order.Lt -> True
        _ -> False
      }
      case at_goal {
        True -> naive_attack(targets)
        False -> {
          let d_foe = case frame.visible_enemies {
            [] -> 999_999.0
            foes -> min_dist_to_contacts(frame.cell, foes)
          }
          case float.compare(d_goal, d_foe) {
            order.Gt -> naive_attack(targets)
            _ -> NoAttack
          }
        }
      }
    }
  }
}

fn exit_threshold_for(roster: List(RosterEntry), id: PlayerId) -> Int {
  case list.find(roster, fn(r) { r.id == id }) {
    Ok(r) -> r.exit_resource_threshold
    Error(_) -> 999_999
  }
}

fn goal_cell_for_agent(
  snapshot: WorldSnapshot,
  id: PlayerId,
  frame: AgentSensorFrame,
  roster: List(RosterEntry),
) -> Cell {
  let exit = case list.find(snapshot.extractions, fn(p) { p.0 == id }) {
    Ok(#(_, c)) -> c
    Error(Nil) ->
      case list.find(snapshot.anchors, fn(p) { p.0 == id }) {
        Ok(#(_, c)) -> c
        Error(Nil) -> frame.cell
      }
  }
  case frame.resources_carried >= exit_threshold_for(roster, id) {
    True -> exit
    False ->
      case frame.agent_class {
        Tank ->
          case below_half_hp(frame) {
            True -> exit
            False ->
              case nearest_visible_pile_cell(frame) {
                Ok(c) -> c
                Error(_) ->
                  case nearest_pile_cell(snapshot.resources, frame.cell) {
                    Ok(pc) -> pc
                    Error(_) -> exit
                  }
              }
          }
        _ ->
          case nearest_pile_cell(snapshot.resources, frame.cell) {
            Ok(pc) -> pc
            Error(_) -> exit
          }
      }
  }
}

/// Class-shaped policy: Scouts keep standoff; Tanks path with threat awareness,
/// and below half HP beeline exit, back off using their own detection/attack bands,
/// and stop attacking so they are not held in place by `tank_attack`; healthy
/// Assassins hunt, wounded ones stall toward goal and strike only when engaged
/// (`incoming`).
pub fn decisions_from_frames(
  snapshot: WorldSnapshot,
  escaped: List(PlayerId),
  frames: List(#(PlayerId, AgentSensorFrame)),
  roster: List(RosterEntry),
) -> DecisionState {
  DecisionState(
    by_agent: list.map(frames, fn(pair) {
      let #(id, frame) = pair
      let goal = goal_cell_for_agent(snapshot, id, frame, roster)
      #(id, naive_action(frame, goal, escaped))
    }),
  )
}
