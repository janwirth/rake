# Escape Arena — game spec

**Stack:** `../hot_skeleton` is a **helper** to ship a **Gleam serve** UI quickly. Game/sim lives here (Gleam); LLM **stubbed** until wired.

## World

| Item    | Value                                                                                                          |
| ------- | -------------------------------------------------------------------------------------------------------------- |
| Map     | 100×100 grid (integer cells)                                                                                   |
| Players | 4, all AI-controlled                                                                                           |
| Ranges  | **Euclidean** **`Float`**, **`floor(dist) <=`** **30** / **10** / **3** (sensor / attack / escape) |
| Move    | **1** cell per agent per **Step**, to any of the **8** neighbors (Chebyshev distance **1** per move)           |
| HP      | 10                                                                                                             |
| Attack  | **1** damage per strike; **single** target; **optional** (may **decline** attack)                              |

**Step:** Player presses **Step** once. Decisions are **parallel** (no advantage from id order).

1. **Attack phase:** Every living agent **attacks** from its **tile at step start** (parallel). Trades allowed; casualties applied before movement.
2. **Move phase:** Survivors **move** one cell (**parallel**). **No collision:** agents may **share** a cell.

**Bounds:** **Top-left** is **`Cell(0, 0)`**. **+x** = **E** (right), **+y** = **S** (down). **N** decreases **`y`**; **S** increases **`y`**; **W** decreases **`x`**; **E** increases **`x`**; diagonals compose. Coordinates **clamp** to **0..99**; UI offers only **legal** moves.

**Spawns (anchors):** **5** cells inward **toward the center** from each corner (fixed id → cell):

| `PlayerId` | Corner        | Anchor `Cell(x, y)` |
| ---------- | ------------- | ------------------- |
| `0`        | top-left      | `(5, 5)`            |
| `1`        | top-right     | `(94, 5)`           |
| `2`        | bottom-left   | `(5, 94)`           |
| `3`        | bottom-right  | `(94, 94)`          |

**Ranges (math):** Euclidean distance as **`Float`**. **In-range** tests use **`Float.floor(distance) <= threshold`** (thresholds **30** sensor, **10** attack, **3** escape disk from anchors).

**Win (escape):** **`floor(distance) <= 3`** to **any other** player’s anchor. **Multiple** agents may escape; match **continues** until you define a stop condition (e.g. **all** escaped or **≤1** active—implementation). **`SystemStatus.escaped`** lists everyone who has escaped; escaped agents **do not** run attack/move phases (**resolver skips** them).

**Objectives (UI + sensor frame):** For each agent, list **every other** anchor with **Float** distance (and/or floored for display—be consistent with range rules).

**Movement policy:** Heading **auto-repeats** each Step until **new information** forces **re-decision** (enemy enters **30** / **10**, init, etc.).

**0 HP:** **Gravestone**; **inert**, no blocking.

**Decisions (v0):** **Stub AI = hold** (no move/attack until human sets strip). **Human-in-the-loop:** user operates controls; **event prompts** are **informational** (future LLM may supply intents—out of scope until wired).

## AI agents (future / prompts)

- Four agents, **minimal** prompts, **four personalities** (wording TBD).
- **Re-decide on events:** **Init**, enemy in **30**, enemy in **10**.
- After each Step, track **newly** in-range contacts for prompts and UI.

## UI (v0)

### Design

- **Monospace**; **Tailwind**; dense B/W; **opacity / hover** — **no** extra container backgrounds; **no borders** (spacing/gap only).

### Map

- 100×100 grid; **one dot per living player** (+ gravestones); global **Step**.
- **Range viz:** **no** global “selected agent”. **Each agent row** exposes controls (e.g. toggles) to show **that** agent’s **≤10** / **≤30** disks on the map (distinct opacity or stroke so overlays don’t rely on borders).

### Per-agent strip (below map)

- **Stats:** HP, cell, heading, compact flags.
- **Overrides:** **map 8-way** move; **attack** target pick or **decline**; only **valid** moves + **valid** targets from sensor/input rules.
- **Sensor text:** enemies in **sensor (30)** by **goal-relative** octant: **forward** = toward **nearest** other anchor (Euclidean; tie **lower `PlayerId`**). Also show **incoming:** opponents who **could attack** this agent (**≤10**), with **goal-relative bearing** to them (`targeted` / threat sense).

## Logic architecture

Two boundaries for testing and UI wiring:

1. **Sensors / system status** — read-only `WorldSnapshot` + `SystemStatus` + **per-agent** `AgentSensorFrame` (includes `valid_*` lists for UI).
2. **Decisions / action** — **`DecisionState`** = current **selections** (input). **`ActionModuleOutput`** = **resolver-ready** intents (output). Module: `ActionModuleInput` → `ActionModuleOutput`.

Types below are **Gleam-shaped**; names and fields are the contract to verify against `src/`.

---

### 1. Sensors & system status (types)

```gleam
/// Newtype; values `PlayerId(0)` .. `PlayerId(3)` in v0
pub type PlayerId {
  PlayerId(Int)
}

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

pub type AgentBody {
  id: PlayerId
  cell: Cell
  hp: Int
}

/// Derived: `body.hp > 0` (never store a redundant `alive` flag)
pub fn agent_alive(body: AgentBody) -> Bool

/// Immutable slice of world for sensing / stepping
pub type WorldSnapshot {
  step_index: Int
  agents: List(AgentBody)
  /// Spawn anchor per player (lookup in code)
  anchors: List(#(PlayerId, Cell))
}

/// Escape helpers for this frame
pub type OtherAnchor {
  owner: PlayerId
  anchor: Cell
  distance: Float
}

/// Enemy seen in sensor radius (30), Euclidean from `self`
pub type SensorContact {
  enemy: PlayerId
  cell: Cell
  distance: Float
  sector_goal_relative: Dir8
  in_attack_range: Bool
}

/// Opponent that can strike this agent (distance ≤ 10), bearing in goal-relative frame
pub type IncomingThreat {
  from: PlayerId
  cell: Cell
  distance: Float
  sector_goal_relative: Dir8
}

/// One agent’s full perception + validity (feeds strip + prompt text)
pub type AgentSensorFrame {
  self: PlayerId
  cell: Cell
  hp: Int
  /// Last *applied* `Step` direction for repeat/display; if never stepped, use `N`
  heading: Dir8
  objectives: List(OtherAnchor)
  visible_enemies: List(SensorContact)
  incoming: List(IncomingThreat)
  valid_moves: List(Dir8)
  valid_attack_targets: List(PlayerId)
}

/// Global HUD / orchestration (derive `game_over` from `escaped` + rules as needed)
pub type SystemStatus {
  snapshot: WorldSnapshot
  escaped: List(PlayerId)
  game_over: Bool
}

pub type SensorInput {
  world: WorldSnapshot
  for_agent: PlayerId
}

pub type SensorOutput {
  frame: AgentSensorFrame
}

pub type SensorBatchOutput {
  system: SystemStatus
  frames: List(#(PlayerId, AgentSensorFrame))
}
```

**Notes**

- `sector_goal_relative`: bearing from **self** to contact, bucketed into **8** wedges whose **N** points at **nearest** `OtherAnchor.owner` (tie: lower id).
- `visible_enemies`: **`floor(dist) <= 30`** from **self.cell**.
- `valid_moves`: neighbors inside **0..99** after **clamp** rule.
- `valid_attack_targets`: agents with `agent_alive` and **`floor(dist) <= 10`** from **self.cell**; UI may still let user **decline** attack.
- **Sensor / attack / escape** radius checks: **`floor(euclidean_distance) <=`** threshold (**30** / **10** / **3**).
- **Living** checks use **`agent_alive`** everywhere (resolver, sensor, UI).
- **Illegal `Target`** at resolve (not in `valid_attack_targets` / dead): **panic** — UI must only submit legal picks; attack phase is before move, so invariants should hold.

---

### 2. Decisions / action module (types)

```gleam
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
  move: MoveIntent
  attack: AttackIntent
}

/// Current selections (strip / LLM draft): what each agent **will** do next
pub type DecisionState {
  /// Four entries in v0: one `AgentAction` per `PlayerId`
  by_agent: List(#(PlayerId, AgentAction))
}

/// **Input** to the action module: world context + latest perception + **current** `DecisionState`
pub type ActionModuleInput {
  world: WorldSnapshot
  perception: List(AgentSensorFrame)
  decisions: DecisionState
}

/// **Output** from the action module: **resolver-ready** intents (validated / normalized copy)
pub type ActionModuleOutput {
  by_agent: List(#(PlayerId, AgentAction))
}
```

**Notes**

- **Stub default:** each row **`Stay` + `NoAttack`** until the user edits the strip.
- **`DecisionState`:** **Always four** `#(PlayerId, AgentAction)` entries (**0–3**). Resolver **ignores** slots for agents who are **dead** or **escaped** (no-op). UI may gray them out.
- **Auto-repeat:** **Engine** applies repeat **`Step(d)`** from sim state. **`DecisionState`** stays as the user’s **last explicit** picks so you can spam **Step** without the strip rewriting—repeat is **not** mirrored back into `DecisionState`.
- **`ActionModuleOutput`:** feed **step resolver** (attack from **start tile**, then **move**).

---

## Execution plan (implementation order)

1. **Hot skeleton** — Integrate `../hot_skeleton`; ship the **example TODO app** pattern as the shell (Gleam serve, static/live wiring as in that project).
2. **Map (static)** — Render the **100×100** grid using **hard-coded** positions / anchors inside **pure render** paths (no **`Step`**, no world **update** yet).
3. **Agent rows** — Below the map: **four** strips per **SPEC** — stats, **8-way** move + attack/decline controls, sensor readout placeholders, per-row range toggles (monospace, Tailwind, no borders).
4. **Step / update** — Add **`Step`** and the **update** pipeline: **`DecisionState`** → resolver (attack phase → move phase) → same render path as (2)–(3), fed from **live** state.

Work in this order so layout and controls exist before simulation plumbing.
