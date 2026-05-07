import escape_arena/class_profile as profile
import escape_arena/geometry
import escape_arena/types.{
  type AgentSensorFrame, type Cell, type Dir8, type OtherAnchor, type PlayerId,
  type ResourcePile, type SensorBatchOutput, type SensorInput, type SensorOutput,
  type WorldSnapshot, AgentSensorFrame, IncomingThreat, N, OtherAnchor,
  SensorBatchOutput, SensorContact, SensorOutput, SystemStatus,
  extraction_objective_owner,
  agent_alive,
}
import gleam/dict.{type Dict}
import gleam/list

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
  player_ids: List(PlayerId),
) -> SensorBatchOutput {
  let frames =
    list.map(player_ids, fn(id) {
      #(id, build_frame(snapshot, id, headings, escaped))
    })
  let system = SystemStatus(snapshot:, escaped:)
  SensorBatchOutput(system:, frames:)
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
  let heading = case dict.get(headings, for_agent) {
    Ok(d) -> d
    Error(_) -> N
  }
  let st = profile.stats(self_body.class)
  let foes =
    list.filter(world.agents, fn(a) {
      a.id != for_agent && agent_alive(a) && !list_contains_id(escaped, a.id)
    })
  let visible =
    list.filter(foes, fn(a) {
      geometry.floored_distance_le(
        geometry.euclidean(self_body.cell, a.cell),
        st.detection_range,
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
        map_bearing: world_toward,
        in_attack_range: geometry.floored_distance_le(
          dist,
          st.attack_range,
        ),
      )
    })
  let incoming_enemies =
    list.filter(foes, fn(a) {
      geometry.floored_distance_le(
        geometry.euclidean(self_body.cell, a.cell),
        st.attack_range,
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
        map_bearing: world_toward,
      )
    })
  let valid_attacks =
    list.filter_map(foes, fn(a) {
      case
        geometry.floored_distance_le(
          geometry.euclidean(self_body.cell, a.cell),
          st.attack_range,
        )
      {
        True -> Ok(a.id)
        False -> Error(Nil)
      }
    })
  let visible_piles = visible_resources(self_body.cell, world.resources, st.detection_range)
  AgentSensorFrame(
    self: for_agent,
    cell: self_body.cell,
    hp: self_body.hp,
    max_hp: st.max_hp,
    agent_class: self_body.class,
    heading:,
    objectives:,
    visible_enemies:,
    incoming:,
    valid_moves: geometry.valid_moves_from(self_body.cell),
    valid_attack_targets: valid_attacks,
    detection_range: st.detection_range,
    attack_range: st.attack_range,
    resources_carried: self_body.resources,
    visible_resource_piles: visible_piles,
  )
}

fn list_contains_id(ids: List(PlayerId), id: PlayerId) -> Bool {
  list.any(ids, fn(i) { i == id })
}

fn visible_resources(
  self_cell: Cell,
  piles: List(ResourcePile),
  detection_range: Int,
) -> List(#(Cell, Int, Float)) {
  list.filter_map(piles, fn(p) {
    let dist = geometry.euclidean(self_cell, p.cell)
    case geometry.floored_distance_le(dist, detection_range) {
      False -> Error(Nil)
      True -> Ok(#(p.cell, p.amount, dist))
    }
  })
}

fn build_objectives(
  world: WorldSnapshot,
  for_agent: PlayerId,
  self_cell: Cell,
) -> List(OtherAnchor) {
  case list.find(world.extractions, fn(p) { p.0 == for_agent }) {
    Error(Nil) -> []
    Ok(#(_, ext_cell)) -> {
      let d = geometry.euclidean(self_cell, ext_cell)
      [
        OtherAnchor(
          owner: extraction_objective_owner,
          anchor: ext_cell,
          distance: d,
        ),
      ]
    }
  }
}
