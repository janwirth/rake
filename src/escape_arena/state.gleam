import escape_arena/arena_config as ac
import escape_arena/class_profile as profile
import escape_arena/extraction
import escape_arena/geometry
import escape_arena/types.{
  type AgentBody, type Cell, type DecisionState, type Dir8,
  type PlayerId, type ResourcePile, type RejoinReason, type RosterEntry,
  type WorldSnapshot, AgentAction, AgentBody, Cell, DecisionState, N, NoAttack,
  ResourcePile, Stay, WorldSnapshot,
}
import gleam/crypto
import gleam/dict.{type Dict}
import gleam/int
import gleam/list

/// Re-exported for UI / sim; see `arena_config`.
pub const arena_width: Int = ac.width
pub const arena_height: Int = ac.height

/// Legacy cap for code that predates classes; prefer `frame.max_hp`.
pub const agent_max_hp: Int = 10

pub type SimState {
  SimState(
    snapshot: WorldSnapshot,
    escaped: List(PlayerId),
    headings: Dict(PlayerId, Dir8),
    /// Running total: carried resources converted to points on each successful escape.
    scores: Dict(PlayerId, Int),
    /// Match roster: ids and classes from `players.json`.
    roster: List(RosterEntry),
    /// FIFO queue for timed re-entry (dead or escaped).
    rejoin_queue: List(#(PlayerId, RejoinReason)),
  )
}

fn anchor_positions(n: Int) -> List(Cell) {
  let w = arena_width
  let h = arena_height
  let max_x = w - 6
  let max_y = h - 6
  let mid_x = w / 2
  let mid_y = h / 2
  case n {
    1 -> [Cell(mid_x, mid_y)]
    2 -> [Cell(5, 5), Cell(max_x, max_y)]
    3 -> [Cell(5, 5), Cell(max_x, 5), Cell(5, max_y)]
    4 -> [Cell(5, 5), Cell(max_x, 5), Cell(5, max_y), Cell(max_x, max_y)]
    5 -> [
      Cell(5, 5),
      Cell(max_x, 5),
      Cell(5, max_y),
      Cell(max_x, max_y),
      Cell(mid_x, mid_y),
    ]
    _ -> [Cell(5, 5)]
  }
}

pub fn roster_player_ids(roster: List(RosterEntry)) -> List(PlayerId) {
  list.map(roster, fn(r) { r.id })
  |> list.sort(geometry.compare_player_id)
}

pub fn initial_snapshot(roster: List(RosterEntry)) -> WorldSnapshot {
  let roster_sorted =
    list.sort(roster, fn(a, b) { geometry.compare_player_id(a.id, b.id) })
  let positions = anchor_positions(list.length(roster_sorted))
  let anchors =
    list.map(list.zip(roster_sorted, positions), fn(z) {
      let #(r, cell) = z
      #(r.id, cell)
    })
  let agents =
    list.map(list.zip(roster_sorted, positions), fn(z) {
      let #(r, cell) = z
      let cap = profile.stats(r.class).max_hp
      AgentBody(id: r.id, cell:, hp: cap, class: r.class, resources: 0)
    })
  let extractions =
    list.map(anchors, fn(pair) {
      let #(id, spawn_cell) = pair
      #(
        id,
        extraction.choose_extraction_for_player(
          arena_width,
          arena_height,
          spawn_cell,
        ),
      )
    })
  let resources = initial_resource_piles(agents, anchors, extractions)
  WorldSnapshot(step_index: 0, agents:, anchors:, extractions:, resources:)
}

fn cell_blocked(
  c: Cell,
  agents: List(AgentBody),
  anchors: List(#(PlayerId, Cell)),
  extractions: List(#(PlayerId, Cell)),
) -> Bool {
  let cells =
    list.append(
      list.map(agents, fn(a) { a.cell }),
      list.append(
        list.map(anchors, fn(p) { p.1 }),
        list.map(extractions, fn(p) { p.1 }),
      ),
    )
  list.any(cells, fn(o) { o.x == c.x && o.y == c.y })
}

fn random_int_below(max: Int) -> Int {
  case max <= 0 {
    True -> 0
    False -> {
      let u = case crypto.strong_random_bytes(4) {
        <<a, b, c, d>> -> a * 16_777_216 + b * 65_536 + c * 256 + d
        _ -> 0
      }
      case int.modulo(u, max) {
        Ok(m) -> m
        Error(_) -> 0
      }
    }
  }
}

fn random_resource_amount() -> Int {
  let b = crypto.strong_random_bytes(1)
  case b {
    <<x>> ->
      case int.remainder(x, 7) {
        Ok(r) -> 3 + r
        Error(_) -> 5
      }
    _ -> 5
  }
}

fn cell_occupied_by_pile(piles: List(ResourcePile), c: Cell) -> Bool {
  list.any(piles, fn(p) { p.cell.x == c.x && p.cell.y == c.y })
}

fn try_random_resource_pile(
  agents: List(AgentBody),
  anchors: List(#(PlayerId, Cell)),
  extractions: List(#(PlayerId, Cell)),
  existing: List(ResourcePile),
  attempts_left: Int,
) -> Result(ResourcePile, Nil) {
  case attempts_left <= 0 {
    True -> Error(Nil)
    False -> {
      let x = random_int_below(ac.width)
      let y = random_int_below(ac.height)
      let c = Cell(x:, y:)
      let blocked =
        cell_blocked(c, agents, anchors, extractions)
        || cell_occupied_by_pile(existing, c)
      case blocked {
        True ->
          try_random_resource_pile(
            agents,
            anchors,
            extractions,
            existing,
            attempts_left - 1,
          )
        False -> Ok(ResourcePile(cell: c, amount: random_resource_amount()))
      }
    }
  }
}

/// Roughly as many piles as the old fixed layout; cells and amounts are random.
const initial_resource_pile_target: Int = 9

fn initial_resource_piles(
  agents: List(AgentBody),
  anchors: List(#(PlayerId, Cell)),
  extractions: List(#(PlayerId, Cell)),
) -> List(ResourcePile) {
  initial_resource_piles_loop(
    initial_resource_pile_target,
    [],
    agents,
    anchors,
    extractions,
  )
}

fn initial_resource_piles_loop(
  remaining: Int,
  acc: List(ResourcePile),
  agents: List(AgentBody),
  anchors: List(#(PlayerId, Cell)),
  extractions: List(#(PlayerId, Cell)),
) -> List(ResourcePile) {
  case remaining <= 0 {
    True -> acc
    False ->
      case try_random_resource_pile(agents, anchors, extractions, acc, 64) {
        Error(Nil) ->
          initial_resource_piles_loop(
            remaining - 1,
            acc,
            agents,
            anchors,
            extractions,
          )
        Ok(pile) ->
          initial_resource_piles_loop(
            remaining - 1,
            [pile, ..acc],
            agents,
            anchors,
            extractions,
          )
      }
  }
}

/// Tries to place one new pile on an unoccupied cell; returns `piles` unchanged if no cell found.
pub fn add_random_resource_pile(
  piles: List(ResourcePile),
  agents: List(AgentBody),
  anchors: List(#(PlayerId, Cell)),
  extractions: List(#(PlayerId, Cell)),
) -> List(ResourcePile) {
  case try_random_resource_pile(agents, anchors, extractions, piles, 64) {
    Error(Nil) -> piles
    Ok(p) -> [p, ..piles]
  }
}

pub fn stub_decisions(roster: List(RosterEntry)) -> DecisionState {
  let ids = roster_player_ids(roster)
  DecisionState(
    by_agent: list.map(ids, fn(id) {
      #(id, AgentAction(move: Stay, attack: NoAttack))
    }),
  )
}

pub fn initial_headings(roster: List(RosterEntry)) -> Dict(PlayerId, Dir8) {
  dict.from_list(list.map(roster_player_ids(roster), fn(id) { #(id, N) }))
}

pub fn initial_sim(roster: List(RosterEntry)) -> SimState {
  SimState(
    snapshot: initial_snapshot(roster),
    escaped: [],
    headings: initial_headings(roster),
    scores: dict.new(),
    roster:,
    rejoin_queue: [],
  )
}
