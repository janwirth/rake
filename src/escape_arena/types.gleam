//// Types from SPEC.md — contract for sensors, decisions, resolver.

/// Newtype; numeric ids are typically `0`..`4` (up to five players on the map).
pub type PlayerId {
  PlayerId(Int)
}

/// Why this agent is waiting to re-enter the arena (timed join queue).
pub type RejoinReason {
  RejoinFromDeath
  RejoinFromEscape
}

/// Sentinel `PlayerId` for [`OtherAnchor`] rows that mark the personal extraction tile.
pub const extraction_objective_owner: PlayerId = PlayerId(63)

pub type Cell {
  Cell(x: Int, y: Int)
}

/// Map-fixed: origin top-left; N decreases y, E increases x (+y is S)
pub type Dir8 {
  N
  NE
  E
  SE
  S
  SW
  W
  NW
}

pub type AgentClass {
  Scout
  Tank
  Assassin
}

/// One configured contestant from `players.json` (id, class, moniker, loot cap before heading home).
pub type RosterEntry {
  RosterEntry(
    id: PlayerId,
    class: AgentClass,
    display_name: String,
    /// At or above this carried amount, naive AI prioritizes extraction over new pickups.
    exit_resource_threshold: Int,
  )
}

/// Neutral pickup on the map; any living agent can collect by entering the cell.
pub type ResourcePile {
  ResourcePile(cell: Cell, amount: Int)
}

pub type AgentBody {
  AgentBody(id: PlayerId, cell: Cell, hp: Int, class: AgentClass, resources: Int)
}

/// Derived: `body.hp > 0` (never store a redundant `alive` flag)
pub fn agent_alive(body: AgentBody) -> Bool {
  body.hp > 0
}

/// Immutable slice of world for sensing / stepping
pub type WorldSnapshot {
  WorldSnapshot(
    step_index: Int,
    agents: List(AgentBody),
    /// Spawn / home tiles per player (rings on the map)
    anchors: List(#(PlayerId, Cell)),
    /// Per-player extraction cell (≥70 Euclidean from that player's spawn).
    extractions: List(#(PlayerId, Cell)),
    /// Shared resource pickups (not owned by any player).
    resources: List(ResourcePile),
  )
}

/// Escape helpers for this frame
pub type OtherAnchor {
  OtherAnchor(owner: PlayerId, anchor: Cell, distance: Float)
}

/// Enemy seen in this agent’s sensor disc (`floor(dist) ≤ detection_range`).
pub type SensorContact {
  SensorContact(
    enemy: PlayerId,
    cell: Cell,
    distance: Float,
    /// Map-fixed direction self.cell → enemy (N = −y on grid).
    map_bearing: Dir8,
    in_attack_range: Bool,
  )
}

/// Opponent within this agent’s strike distance (`floor(dist) ≤ attack_range`)
pub type IncomingThreat {
  IncomingThreat(
    from: PlayerId,
    cell: Cell,
    distance: Float,
    map_bearing: Dir8,
  )
}

/// One agent’s full perception + validity (feeds strip + prompt text)
pub type AgentSensorFrame {
  AgentSensorFrame(
    self: PlayerId,
    cell: Cell,
    hp: Int,
    /// Max HP for this agent’s class (HP bar, re-rolls on reset only).
    max_hp: Int,
    agent_class: AgentClass,
    /// Last *applied* `Step` direction for repeat/display; if never stepped, use `N`
    heading: Dir8,
    objectives: List(OtherAnchor),
    visible_enemies: List(SensorContact),
    incoming: List(IncomingThreat),
    valid_moves: List(Dir8),
    valid_attack_targets: List(PlayerId),
    /// Sensor disc: `floor(dist) ≤ detection_range`
    detection_range: Int,
    /// Strike disc: `floor(dist) ≤ attack_range`
    attack_range: Int,
    /// Units this agent is carrying (dropped on death, gathered from piles).
    resources_carried: Int,
    /// Piles visible in the sensor disc: `(cell, amount, distance)`.
    visible_resource_piles: List(#(Cell, Int, Float)),
  )
}

/// Global HUD / orchestration snapshot for sensors.
pub type SystemStatus {
  SystemStatus(
    snapshot: WorldSnapshot,
    escaped: List(PlayerId),
  )
}

pub type SensorInput {
  SensorInput(world: WorldSnapshot, for_agent: PlayerId)
}

pub type SensorOutput {
  SensorOutput(frame: AgentSensorFrame)
}

pub type SensorBatchOutput {
  SensorBatchOutput(
    system: SystemStatus,
    frames: List(#(PlayerId, AgentSensorFrame)),
  )
}

pub type AttackIntent {
  NoAttack
  Target(PlayerId)
}

pub type MoveIntent {
  /// One cell in one of eight grid directions
  Step(Dir8)
  /// Stub default / explicit hold: no displacement this Step
  Stay
}

/// One agent’s movement + attack choice
pub type AgentAction {
  AgentAction(move: MoveIntent, attack: AttackIntent)
}

/// Current selections (strip / LLM draft): what each agent **will** do next
pub type DecisionState {
  DecisionState(by_agent: List(#(PlayerId, AgentAction)))
}

/// **Input** to the action module: world context + latest perception + **current** `DecisionState`
pub type ActionModuleInput {
  ActionModuleInput(
    world: WorldSnapshot,
    perception: List(AgentSensorFrame),
    decisions: DecisionState,
  )
}

/// **Output** from the action module: **resolver-ready** intents (validated / normalized copy)
pub type ActionModuleOutput {
  ActionModuleOutput(by_agent: List(#(PlayerId, AgentAction)))
}
