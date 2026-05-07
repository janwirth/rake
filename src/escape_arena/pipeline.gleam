import escape_arena/action_module
import escape_arena/resolver
import escape_arena/sensor
import escape_arena/state.{type SimState, SimState}
import escape_arena/types.{
  type DecisionState, type PlayerId, type WorldSnapshot, ActionModuleInput,
  AgentAction, DecisionState, NoAttack, Stay,
}
import gleam/list

pub fn step(sim: SimState, decisions: DecisionState) -> SimState {
  let decisions = sanitize(decisions, sim.snapshot, sim.escaped)
  let batch =
    sensor.sensor_batch(
      sim.snapshot,
      sim.escaped,
      sim.headings,
      state.roster_player_ids(sim.roster),
    )
  let perception = list.map(batch.frames, fn(p) { p.1 })
  let input =
    ActionModuleInput(world: sim.snapshot, perception:, decisions:)
  let out = action_module.run(input)
  let res =
    resolver.resolve(
      sim.snapshot,
      sim.escaped,
      sim.headings,
      out.by_agent,
      sim.scores,
      sim.rejoin_queue,
    )
  SimState(
    snapshot: res.snapshot,
    escaped: res.escaped,
    headings: res.headings,
    scores: res.scores,
    roster: sim.roster,
    rejoin_queue: res.rejoin_queue,
  )
}

fn sanitize(
  decisions: DecisionState,
  snapshot: WorldSnapshot,
  escaped: List(PlayerId),
) -> DecisionState {
  DecisionState(
    by_agent: list.map(decisions.by_agent, fn(pair) {
      let #(id, act) = pair
      case list.contains(escaped, id) {
        True -> #(id, AgentAction(move: Stay, attack: NoAttack))
        False ->
          case list.find(snapshot.agents, fn(a) { a.id == id }) {
            Ok(b) ->
              case b.hp > 0 {
                True -> #(id, act)
                False -> #(id, AgentAction(move: Stay, attack: NoAttack))
              }
            Error(_) -> #(id, AgentAction(move: Stay, attack: NoAttack))
          }
      }
    }),
  )
}
