import escape_arena/arena_config as ac
import escape_arena/class_profile as profile
import escape_arena/extraction
import escape_arena/types.{
  type DecisionState, type Dir8, type PlayerId, type WorldSnapshot, AgentAction,
  type AgentClass, AgentBody, Assassin, Cell, DecisionState, N, NoAttack,
  PlayerId as Pid, Scout, Stay, Tank, WorldSnapshot,
}
import gleam/crypto
import gleam/int
import gleam/dict.{type Dict}
import gleam/list

/// Re-exported for UI / sim; see `arena_config`.
pub const arena_width: Int = ac.width
pub const arena_height: Int = ac.height

/// Legacy cap for code that predates classes; prefer `frame.max_hp`.
pub const agent_max_hp: Int = 10

fn random_class() -> AgentClass {
  case crypto.strong_random_bytes(1) {
    <<b>> ->
      case int.remainder(b, 3) {
        Ok(0) -> Scout
        Ok(1) -> Tank
        _ -> Assassin
      }
    _ -> Scout
  }
}

fn random_class_list() -> List(AgentClass) {
  [random_class(), random_class(), random_class(), random_class()]
}

pub type SimState {
  SimState(
    snapshot: WorldSnapshot,
    escaped: List(PlayerId),
    headings: Dict(PlayerId, Dir8),
    game_over: Bool,
  )
}

pub fn initial_snapshot() -> WorldSnapshot {
  let max_x = arena_width - 6
  let max_y = arena_height - 6
  let anchors = [
    #(Pid(0), Cell(5, 5)),
    #(Pid(1), Cell(max_x, 5)),
    #(Pid(2), Cell(5, max_y)),
    #(Pid(3), Cell(max_x, max_y)),
  ]
  let classes = random_class_list()
  let agents =
    list.map(list.zip(anchors, classes), fn(pair) {
      let #(#(id, cell), cls) = pair
      let cap = profile.stats(cls).max_hp
      AgentBody(id:, cell:, hp: cap, class: cls)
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
  WorldSnapshot(step_index: 0, agents:, anchors:, extractions:)
}

pub fn stub_decisions() -> DecisionState {
  let ids = all_ids()
  DecisionState(
    by_agent: list.map(ids, fn(id) {
      #(id, AgentAction(move: Stay, attack: NoAttack))
    }),
  )
}

pub fn initial_headings() -> Dict(PlayerId, Dir8) {
  dict.from_list(list.map(all_ids(), fn(id) { #(id, N) }))
}

pub fn initial_sim() -> SimState {
  SimState(
    snapshot: initial_snapshot(),
    escaped: [],
    headings: initial_headings(),
    game_over: False,
  )
}

fn all_ids() -> List(PlayerId) {
  [Pid(0), Pid(1), Pid(2), Pid(3)]
}
