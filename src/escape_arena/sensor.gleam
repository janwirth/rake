import escape_arena/geometry
import escape_arena/types.{
  type AgentSensorFrame, type Cell, type Dir8, type OtherAnchor, type PlayerId,
  type SensorBatchOutput, type SensorInput, type SensorOutput,
  type WorldSnapshot, AgentSensorFrame, IncomingThreat, N, OtherAnchor,
  PlayerId as Pid, SensorBatchOutput, SensorContact, SensorOutput, SystemStatus,
  agent_alive,
}
import gleam/dict.{type Dict}
import gleam/float
import gleam/list
import gleam/order

pub fn run_sensor(
  input: SensorInput,
  headings: Dict(PlayerId, Dir8),
  escaped: List(PlayerId),
) -> SensorOutput {
  let frame = build_frame(input.world, input.for_agent, headings, escaped)
  SensorOutput(frame:)
}

pub fn sensor_batch(
  snapshot: WorldSnapshot,
  escaped: List(PlayerId),
  headings: Dict(PlayerId, Dir8),
  game_over: Bool,
) -> SensorBatchOutput {
  let frames =
    all_ids()
    |> list.map(fn(id) { #(id, build_frame(snapshot, id, headings, escaped)) })
  let system = SystemStatus(snapshot:, escaped:, game_over:)
  SensorBatchOutput(system:, frames:)
}

fn all_ids() -> List(PlayerId) {
  [Pid(0), Pid(1), Pid(2), Pid(3)]
}

fn build_frame(
  world: WorldSnapshot,
  for_agent: PlayerId,
  headings: Dict(PlayerId, Dir8),
  escaped: List(PlayerId),
) -> AgentSensorFrame {
  let assert Ok(self_body) =
    list.find(world.agents, fn(a) { a.id == for_agent })
  let objectives = build_objectives(world, for_agent, self_body.cell)
  let forward = goal_forward_sector(objectives, self_body.cell)
  let heading = case dict.get(headings, for_agent) {
    Ok(d) -> d
    Error(_) -> N
  }
  let foes =
    list.filter(world.agents, fn(a) {
      a.id != for_agent && agent_alive(a) && !list_contains_id(escaped, a.id)
    })
  let visible =
    list.filter(foes, fn(a) {
      geometry.floored_distance_le(
        geometry.euclidean(self_body.cell, a.cell),
        30,
      )
    })
  let visible_enemies =
    list.map(visible, fn(enemy) {
      let dist = geometry.euclidean(self_body.cell, enemy.cell)
      let world_toward = geometry.dir8_between(self_body.cell, enemy.cell)
      SensorContact(
        enemy: enemy.id,
        cell: enemy.cell,
        distance: dist,
        sector_goal_relative: geometry.sector_goal_relative(
          forward,
          world_toward,
        ),
        in_attack_range: geometry.floored_distance_le(dist, 10),
      )
    })
  let incoming_enemies =
    list.filter(foes, fn(a) {
      geometry.floored_distance_le(
        geometry.euclidean(self_body.cell, a.cell),
        10,
      )
    })
  let incoming =
    list.map(incoming_enemies, fn(att) {
      let dist = geometry.euclidean(self_body.cell, att.cell)
      let world_toward = geometry.dir8_between(self_body.cell, att.cell)
      IncomingThreat(
        from: att.id,
        cell: att.cell,
        distance: dist,
        sector_goal_relative: geometry.sector_goal_relative(
          forward,
          world_toward,
        ),
      )
    })
  let valid_attacks =
    list.filter_map(foes, fn(a) {
      case
        geometry.floored_distance_le(
          geometry.euclidean(self_body.cell, a.cell),
          10,
        )
      {
        True -> Ok(a.id)
        False -> Error(Nil)
      }
    })
  AgentSensorFrame(
    self: for_agent,
    cell: self_body.cell,
    hp: self_body.hp,
    heading:,
    objectives:,
    visible_enemies:,
    incoming:,
    valid_moves: geometry.valid_moves_from(self_body.cell),
    valid_attack_targets: valid_attacks,
  )
}

fn list_contains_id(ids: List(PlayerId), id: PlayerId) -> Bool {
  list.any(ids, fn(i) { i == id })
}

fn build_objectives(
  world: WorldSnapshot,
  self_id: PlayerId,
  self_cell: Cell,
) -> List(OtherAnchor) {
  list.filter_map(world.anchors, fn(pair) {
    let #(owner, anchor_cell) = pair
    case owner == self_id {
      True -> Error(Nil)
      False -> {
        let d = geometry.euclidean(self_cell, anchor_cell)
        Ok(OtherAnchor(owner:, anchor: anchor_cell, distance: d))
      }
    }
  })
  |> list.sort(fn(a, b) {
    case float.compare(a.distance, b.distance) {
      order.Lt -> order.Lt
      order.Gt -> order.Gt
      order.Eq -> geometry.compare_player_id(a.owner, b.owner)
    }
  })
}

fn goal_forward_sector(objectives: List(OtherAnchor), self_cell: Cell) -> Dir8 {
  case objectives {
    [] -> N
    [o, ..] -> geometry.dir8_between(self_cell, o.anchor)
  }
}
