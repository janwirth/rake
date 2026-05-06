import escape_arena/geometry
import escape_arena/types.{
  type AgentAction, type AgentBody, type Cell, type Dir8, type PlayerId,
  type WorldSnapshot, AgentBody, NoAttack, Stay, Step, Target, WorldSnapshot,
  agent_alive,
}

import gleam/dict.{type Dict}
import gleam/int
import gleam/list

pub type StepResult {
  StepResult(
    snapshot: WorldSnapshot,
    escaped: List(PlayerId),
    headings: Dict(PlayerId, Dir8),
    game_over: Bool,
  )
}

pub fn resolve(
  before: WorldSnapshot,
  escaped_before: List(PlayerId),
  headings_before: Dict(PlayerId, Dir8),
  actions: List(#(PlayerId, AgentAction)),
) -> StepResult {
  let damage = collect_damage(before.agents, escaped_before, actions)
  let after_attack =
    list.map(before.agents, fn(a) {
      case dict.get(damage, a.id) {
        Ok(n) -> AgentBody(..a, hp: int.max(0, a.hp - n))
        Error(_) -> a
      }
    })
  let #(after_move, headings_after) =
    run_move_phase(after_attack, escaped_before, actions, headings_before)
  let escaped_after =
    apply_escapes(after_move, before.extractions, escaped_before)
  let step_index = before.step_index + 1
  let snapshot =
    WorldSnapshot(
      step_index:,
      agents: after_move,
      anchors: before.anchors,
      extractions: before.extractions,
    )
  let game_over = compute_game_over(after_move, escaped_after)
  StepResult(
    snapshot:,
    escaped: escaped_after,
    headings: headings_after,
    game_over:,
  )
}

fn collect_damage(
  agents: List(AgentBody),
  escaped: List(PlayerId),
  actions: List(#(PlayerId, AgentAction)),
) -> Dict(PlayerId, Int) {
  list.fold(actions, dict.new(), fn(dm, pair) {
    let #(id, act) = pair
    case list_contains(escaped, id) {
      True -> dm
      False ->
        case find_body(agents, id) {
          Error(_) -> dm
          Ok(body) ->
            case body.hp > 0 {
              False -> dm
              True ->
                case act.attack {
                  NoAttack -> dm
                  Target(t) -> add_damage(dm, t)
                }
            }
        }
    }
  })
}

fn add_damage(dm: Dict(PlayerId, Int), target: PlayerId) -> Dict(PlayerId, Int) {
  let n = case dict.get(dm, target) {
    Ok(v) -> v
    Error(_) -> 0
  }
  dict.insert(dm, target, n + 1)
}

fn find_body(agents: List(AgentBody), id: PlayerId) -> Result(AgentBody, Nil) {
  list.find(agents, fn(a) { a.id == id })
}

fn run_move_phase(
  agents: List(AgentBody),
  escaped: List(PlayerId),
  actions: List(#(PlayerId, AgentAction)),
  headings: Dict(PlayerId, Dir8),
) -> #(List(AgentBody), Dict(PlayerId, Dir8)) {
  list.fold(agents, #([], headings), fn(acc, a) {
    let #(out, hd) = acc
    case list_contains(escaped, a.id) || a.hp <= 0 {
      True -> #([a, ..out], hd)
      False ->
        case list.key_find(in: actions, find: a.id) {
          Error(_) -> #([a, ..out], hd)
          Ok(act) ->
            case act.move {
              Stay -> #([a, ..out], hd)
              Step(d) -> {
                let next_cell = geometry.step_cell(a.cell, d)
                let na = AgentBody(..a, cell: next_cell)
                let hd2 = dict.insert(hd, a.id, d)
                #([na, ..out], hd2)
              }
            }
        }
    }
  })
  |> fn(acc) {
    let #(rev, hd) = acc
    #(list.reverse(rev), hd)
  }
}

fn apply_escapes(
  agents: List(AgentBody),
  extractions: List(#(PlayerId, Cell)),
  escaped: List(PlayerId),
) -> List(PlayerId) {
  let new_ids =
    list.filter_map(agents, fn(a) {
      case list.find(extractions, fn(p) { p.0 == a.id }) {
        Error(Nil) -> Error(Nil)
        Ok(#(_, ext_cell)) ->
          case
            agent_alive(a)
            && !list_contains(escaped, a.id)
            && touching_extraction(a, ext_cell)
          {
            True -> Ok(a.id)
            False -> Error(Nil)
          }
      }
    })
  list.fold(new_ids, escaped, fn(e, id) {
    case list_contains(e, id) {
      True -> e
      False -> list.append(e, [id])
    }
  })
}

fn touching_extraction(body: AgentBody, extraction: Cell) -> Bool {
  geometry.floored_distance_le(
    geometry.euclidean(body.cell, extraction),
    3,
  )
}

fn compute_game_over(agents: List(AgentBody), escaped: List(PlayerId)) -> Bool {
  let active =
    list.filter(agents, fn(a) {
      agent_alive(a) && !list_contains(escaped, a.id)
    })
  list.length(active) <= 1 || list.length(escaped) >= 4
}

fn list_contains(ids: List(PlayerId), id: PlayerId) -> Bool {
  list.any(ids, fn(i) { i == id })
}
