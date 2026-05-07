import escape_arena/class_profile as profile
import escape_arena/state.{type SimState, SimState}
import escape_arena/types.{
  type AgentBody, type AgentClass, type Cell, type PlayerId, type RejoinReason,
  type RosterEntry, AgentBody, Cell, N, Scout, RejoinFromDeath, RejoinFromEscape,
  WorldSnapshot,
}
import gleam/dict
import gleam/list

/// Maximum simultaneously living, non-escaped agents in the arena.
pub const max_players_on_map: Int = 5

/// Milliseconds between timed rejoin attempts (queue → arena when below cap).
pub const rejoin_tick_ms: Int = 5000

pub fn merge_rejoin_queue(
  existing: List(#(PlayerId, RejoinReason)),
  additions: List(#(PlayerId, RejoinReason)),
) -> List(#(PlayerId, RejoinReason)) {
  let existing_ids = list.map(existing, fn(p) { p.0 })
  let new_ones =
    list.filter(additions, fn(pair) {
      let #(id, _) = pair
      !list.any(existing_ids, fn(e) { e == id })
    })
  list.append(existing, new_ones)
}

pub fn active_in_arena_count(
  agents: List(AgentBody),
  escaped: List(PlayerId),
) -> Int {
  list.count(agents, fn(a) { a.hp > 0 && !list.contains(escaped, a.id) })
}

pub fn try_timed_join(sim: SimState) -> SimState {
  case active_in_arena_count(sim.snapshot.agents, sim.escaped) >= max_players_on_map {
    True -> sim
    False ->
      case sim.rejoin_queue {
        [] -> sim
        [first, ..rest] -> spawn_rejoin(sim, first.0, first.1, rest)
      }
  }
}

fn spawn_rejoin(
  sim: SimState,
  id: PlayerId,
  reason: RejoinReason,
  rest_queue: List(#(PlayerId, RejoinReason)),
) -> SimState {
  let anchor = anchor_cell(sim.snapshot.anchors, id)
  let cls = class_for(sim.roster, id)
  let cap = profile.stats(cls).max_hp
  let agents =
    list.map(sim.snapshot.agents, fn(a) {
      case a.id == id {
        True -> AgentBody(..a, cell: anchor, hp: cap, resources: 0, class: cls)
        False -> a
      }
    })
  let escaped2 = case reason {
    RejoinFromEscape -> list.filter(sim.escaped, fn(e) { e != id })
    RejoinFromDeath -> sim.escaped
  }
  let headings = dict.insert(sim.headings, id, N)
  let snap =
    WorldSnapshot(
      step_index: sim.snapshot.step_index,
      agents:,
      anchors: sim.snapshot.anchors,
      extractions: sim.snapshot.extractions,
      resources: sim.snapshot.resources,
    )
  SimState(
    snapshot: snap,
    escaped: escaped2,
    headings:,
    scores: sim.scores,
    roster: sim.roster,
    rejoin_queue: rest_queue,
  )
}

fn anchor_cell(anchors: List(#(PlayerId, Cell)), id: PlayerId) -> Cell {
  case list.find(anchors, fn(p) { p.0 == id }) {
    Ok(#(_, c)) -> c
    Error(_) -> Cell(x: 0, y: 0)
  }
}

fn class_for(roster: List(RosterEntry), id: PlayerId) -> AgentClass {
  case list.find(roster, fn(r) { r.id == id }) {
    Ok(r) -> r.class
    Error(_) -> Scout
  }
}
