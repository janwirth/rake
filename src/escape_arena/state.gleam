import escape_arena/types.{
  type DecisionState, type Dir8, type PlayerId, type WorldSnapshot, AgentAction,
  AgentBody, Cell, DecisionState, N, NoAttack, PlayerId as Pid, Stay,
  WorldSnapshot,
}
import gleam/dict.{type Dict}
import gleam/list

pub type SimState {
  SimState(
    snapshot: WorldSnapshot,
    escaped: List(PlayerId),
    headings: Dict(PlayerId, Dir8),
    game_over: Bool,
  )
}

pub fn initial_snapshot() -> WorldSnapshot {
  let anchors = [
    #(Pid(0), Cell(5, 5)),
    #(Pid(1), Cell(94, 5)),
    #(Pid(2), Cell(5, 94)),
    #(Pid(3), Cell(94, 94)),
  ]
  let agents =
    list.map(anchors, fn(pair) {
      let #(id, cell) = pair
      AgentBody(id:, cell:, hp: 10)
    })
  WorldSnapshot(step_index: 0, agents:, anchors:)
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
