import escape_arena/arena_config as ac
import escape_arena/class_profile as profile
import escape_arena/geometry
import escape_arena/rejoin
import escape_arena/state as arena_state
import escape_arena/types.{
  type AgentAction, type AgentBody, type Cell, type Dir8, type PlayerId,
  type RejoinReason, type ResourcePile, type WorldSnapshot, AgentBody,
  NoAttack, ResourcePile, RejoinFromDeath, RejoinFromEscape, Stay, Step, Target,
  WorldSnapshot,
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
    scores: Dict(PlayerId, Int),
    rejoin_queue: List(#(PlayerId, RejoinReason)),
  )
}

pub fn resolve(
  before: WorldSnapshot,
  escaped_before: List(PlayerId),
  headings_before: Dict(PlayerId, Dir8),
  actions: List(#(PlayerId, AgentAction)),
  scores_before: Dict(PlayerId, Int),
  rejoin_queue_before: List(#(PlayerId, RejoinReason)),
) -> StepResult {
  let damage = collect_damage(before.agents, escaped_before, actions)
  let after_attack =
    list.map(before.agents, fn(a) {
      case dict.get(damage, a.id) {
        Ok(n) -> AgentBody(..a, hp: int.max(0, a.hp - n))
        Error(_) -> a
      }
    })
  let #(after_death_drops, resources_after_drops) =
    apply_death_resource_drops(before.agents, after_attack, before.resources)
  let #(after_move, headings_after) =
    run_move_phase(
      after_death_drops,
      escaped_before,
      actions,
      headings_before,
    )
  let #(after_collect, resources_final) =
    collect_resources_at_feet(
      after_move,
      resources_after_drops,
      escaped_before,
    )
  let escaped_after =
    apply_escapes(after_collect, before.extractions, escaped_before)
  let scores_after_escape =
    score_new_escapes(
      after_collect,
      escaped_before,
      escaped_after,
      scores_before,
    )
  let step_index = before.step_index + 1
  let fallen = newly_fallen(before.agents, after_collect)
  let arrived = newcomer_escapes(escaped_before, escaped_after)
  let rejoin_additions =
    list.append(
      list.map(fallen, fn(id) { #(id, RejoinFromDeath) }),
      list.map(arrived, fn(id) { #(id, RejoinFromEscape) }),
    )
  let rejoin_queue_after =
    rejoin.merge_rejoin_queue(rejoin_queue_before, rejoin_additions)
  let agents_for_map = zero_carry_if_escaped(after_collect, escaped_after)
  let resources_for_map = case step_index % 10 == 0 && step_index > 0 {
    True ->
      arena_state.add_random_resource_pile(
        resources_final,
        agents_for_map,
        before.anchors,
        before.extractions,
      )
    False -> resources_final
  }
  let snapshot =
    WorldSnapshot(
      step_index:,
      agents: agents_for_map,
      anchors: before.anchors,
      extractions: before.extractions,
      resources: resources_for_map,
    )
  StepResult(
    snapshot:,
    escaped: escaped_after,
    headings: headings_after,
    scores: scores_after_escape,
    rejoin_queue: rejoin_queue_after,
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
                  Target(t) ->
                    case find_body(agents, id) {
                      Error(_) -> dm
                      Ok(att) ->
                        add_damage(
                          dm,
                          t,
                          profile.stats(att.class).attack_damage,
                        )
                    }
                }
            }
        }
    }
  })
}

fn add_damage(
  dm: Dict(PlayerId, Int),
  target: PlayerId,
  amount: Int,
) -> Dict(PlayerId, Int) {
  let n = case dict.get(dm, target) {
    Ok(v) -> v
    Error(_) -> 0
  }
  dict.insert(dm, target, n + amount)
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
                let steps = profile.stats(a.class).move_steps
                let next_cell =
                  step_cells(a.cell, d, steps, ac.width, ac.height)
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

fn score_new_escapes(
  agents: List(AgentBody),
  escaped_before: List(PlayerId),
  escaped_after: List(PlayerId),
  scores: Dict(PlayerId, Int),
) -> Dict(PlayerId, Int) {
  let newcomers =
    list.filter(escaped_after, fn(id) { !list_contains(escaped_before, id) })
  list.fold(newcomers, scores, fn(sc, id) {
    case find_body(agents, id) {
      Ok(body) -> {
        let prev = case dict.get(sc, id) {
          Ok(n) -> n
          Error(_) -> 0
        }
        dict.insert(sc, id, prev + body.resources)
      }
      Error(_) -> sc
    }
  })
}

fn zero_carry_if_escaped(
  agents: List(AgentBody),
  escaped: List(PlayerId),
) -> List(AgentBody) {
  list.map(agents, fn(a) {
    case list_contains(escaped, a.id) {
      True -> AgentBody(..a, resources: 0)
      False -> a
    }
  })
}

fn touching_extraction(body: AgentBody, extraction: Cell) -> Bool {
  geometry.floored_distance_le(
    geometry.euclidean(body.cell, extraction),
    3,
  )
}

fn newcomer_escapes(
  escaped_before: List(PlayerId),
  escaped_after: List(PlayerId),
) -> List(PlayerId) {
  list.filter(escaped_after, fn(id) { !list_contains(escaped_before, id) })
}

fn newly_fallen(
  agents_before: List(AgentBody),
  agents_after: List(AgentBody),
) -> List(PlayerId) {
  list.filter_map(agents_after, fn(a) {
    case a.hp <= 0 {
      False -> Error(Nil)
      True ->
        case find_body(agents_before, a.id) {
          Ok(prev) ->
            case prev.hp > 0 {
              True -> Ok(a.id)
              False -> Error(Nil)
            }
          Error(_) -> Error(Nil)
        }
    }
  })
}

fn list_contains(ids: List(PlayerId), id: PlayerId) -> Bool {
  list.any(ids, fn(i) { i == id })
}

fn apply_death_resource_drops(
  pre_damage: List(AgentBody),
  post_damage: List(AgentBody),
  resources: List(ResourcePile),
) -> #(List(AgentBody), List(ResourcePile)) {
  let agents_out =
    list.map(post_damage, fn(a) {
      case find_body(pre_damage, a.id) {
        Error(_) -> a
        Ok(b) ->
          case b.hp > 0 && a.hp <= 0 && b.resources > 0 {
            True -> AgentBody(..a, resources: 0)
            False -> a
          }
      }
    })
  let resources_out =
    list.fold(post_damage, resources, fn(res, a) {
      case find_body(pre_damage, a.id) {
        Ok(b) ->
          case b.hp > 0 && a.hp <= 0 && b.resources > 0 {
            True -> merge_pile(res, a.cell, b.resources)
            False -> res
          }
        Error(_) -> res
      }
    })
  #(agents_out, resources_out)
}

fn merge_pile(
  piles: List(ResourcePile),
  c: Cell,
  amt: Int,
) -> List(ResourcePile) {
  case amt <= 0 {
    True -> piles
    False ->
      case list.any(piles, fn(p) { p.cell.x == c.x && p.cell.y == c.y }) {
        False -> [ResourcePile(cell: c, amount: amt), ..piles]
        True ->
          list.map(piles, fn(p) {
            case p.cell.x == c.x && p.cell.y == c.y {
              True -> ResourcePile(..p, amount: p.amount + amt)
              False -> p
            }
          })
      }
  }
}

fn collect_resources_at_feet(
  agents: List(AgentBody),
  resources: List(ResourcePile),
  escaped: List(PlayerId),
) -> #(List(AgentBody), List(ResourcePile)) {
  list.fold(collect_id_order(agents), #(agents, resources), fn(acc, pid) {
    let #(ags, res) = acc
    case list.find(ags, fn(a) { a.id == pid }) {
      Error(_) -> acc
      Ok(body) ->
        case body.hp > 0 && !list_contains(escaped, pid) {
          False -> acc
          True -> {
            let range = profile.stats(body.class).move_steps
            let #(got, rest) =
              take_piles_within_collection_range(res, body.cell, range)
            case got {
              0 -> acc
              n -> {
                let ags2 =
                  list.map(ags, fn(a) {
                    case a.id == pid {
                      True -> AgentBody(..a, resources: a.resources + n)
                      False -> a
                    }
                  })
                #(ags2, rest)
              }
            }
          }
        }
    }
  })
}

fn collect_id_order(agents: List(AgentBody)) -> List(PlayerId) {
  list.map(agents, fn(a) { a.id })
  |> list.sort(geometry.compare_player_id)
}

/// Piles with `floor(dist(agent, pile)) ≤ range` (range = class `move_steps`).
fn take_piles_within_collection_range(
  piles: List(ResourcePile),
  agent_cell: Cell,
  range: Int,
) -> #(Int, List(ResourcePile)) {
  let #(sum, rest_rev) =
    list.fold(piles, #(0, []), fn(acc, p) {
      let #(s, rest) = acc
      let d = geometry.euclidean(agent_cell, p.cell)
      case geometry.floored_distance_le(d, range) {
        True -> #(s + p.amount, rest)
        False -> #(s, [p, ..rest])
      }
    })
  #(sum, list.reverse(rest_rev))
}

fn step_cells(cur: Cell, d: Dir8, remaining: Int, w: Int, h: Int) -> Cell {
  case remaining <= 0 {
    True -> cur
    False -> {
      let next = geometry.step_cell(cur, d)
      case next.x >= 0
        && next.y >= 0
        && next.x < w
        && next.y < h
      {
        False -> cur
        True -> step_cells(next, d, remaining - 1, w, h)
      }
    }
  }
}
