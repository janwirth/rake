import escape_arena/geometry
import escape_arena/types.{
  type AgentBody, type Cell, type DecisionState, type PlayerId,
  type WorldSnapshot, NoAttack, Stay, Step, Target,
}
import gleam/int
import gleam/list
import map_renderer/types as sm

pub fn arena_features(
  snapshot: WorldSnapshot,
  escaped: List(PlayerId),
  decisions: DecisionState,
  viz_r10: List(Bool),
  viz_r30: List(Bool),
  selected: PlayerId,
) -> sm.Features {
  let rings =
    list.flatten([
      anchor_rings(snapshot.anchors),
      corpse_rings(snapshot.agents, escaped),
      sensor_rings(snapshot.agents, escaped, viz_r10, viz_r30),
      selection_ring(snapshot.agents, escaped, selected),
    ])
  let guides = intent_guides(snapshot.agents, escaped, decisions)
  let selectables = player_selectables(snapshot.agents, escaped)
  sm.Features(lines: [], guides:, rings:, selectables:)
}

fn to_grid_cell(c: Cell) -> sm.Cell {
  sm.Cell(c.x, c.y)
}

fn anchor_rings(anchors: List(#(PlayerId, Cell))) -> List(sm.Ring) {
  list.map(anchors, fn(pair) {
    let #(owner, c) = pair
    let oid = geometry.id_int(owner)
    sm.Ring(
      center: to_grid_cell(c),
      radius_outer: 0.55,
      radius_inner: 0.0,
      color: player_fill_hex(oid),
      opacity: 0.22,
    )
  })
}

fn corpse_rings(
  agents: List(AgentBody),
  escaped: List(PlayerId),
) -> List(sm.Ring) {
  list.filter_map(agents, fn(a) {
    case list.contains(escaped, a.id) || a.hp > 0 {
      True -> Error(Nil)
      False ->
        Ok(
          sm.Ring(
            center: to_grid_cell(a.cell),
            radius_outer: 0.5,
            radius_inner: 0.0,
            color: "#525252",
            opacity: 0.85,
          ),
        )
    }
  })
}

fn sensor_rings(
  agents: List(AgentBody),
  escaped: List(PlayerId),
  viz_r10: List(Bool),
  viz_r30: List(Bool),
) -> List(sm.Ring) {
  list.flat_map(agents, fn(a) {
    case a.hp > 0 && !list.contains(escaped, a.id) {
      False -> []
      True -> {
        let i = geometry.id_int(a.id)
        let c = to_grid_cell(a.cell)
        let hex = player_fill_hex(i)
        let r30 = case list_at(viz_r30, i) {
          False -> []
          True -> [
            sm.Ring(
              c,
              30.0,
              0.0,
              hex,
              0.1,
            ),
          ]
        }
        let r10 = case list_at(viz_r10, i) {
          False -> []
          True -> [
            sm.Ring(
              c,
              10.0,
              0.0,
              hex,
              0.16,
            ),
          ]
        }
        list.append(r30, r10)
      }
    }
  })
}

fn selection_ring(
  agents: List(AgentBody),
  escaped: List(PlayerId),
  selected: PlayerId,
) -> List(sm.Ring) {
  case list.find(agents, fn(a) { a.id == selected }) {
    Error(_) -> []
    Ok(a) ->
      case a.hp > 0 && !list.contains(escaped, a.id) {
        False -> []
        True -> [
          sm.Ring(
            to_grid_cell(a.cell),
            1.25,
            0.92,
            "#fafafa",
            0.32,
          ),
        ]
      }
  }
}

fn intent_guides(
  agents: List(AgentBody),
  escaped: List(PlayerId),
  decisions: DecisionState,
) -> List(sm.Line) {
  list.flat_map(decisions.by_agent, fn(pair) {
    let #(pid, act) = pair
    case list.find(agents, fn(a) { a.id == pid }) {
      Error(_) -> []
      Ok(body) ->
        case body.hp > 0 && !list.contains(escaped, pid) {
          False -> []
          True -> {
            let i = geometry.id_int(pid)
            let hex = player_fill_hex(i)
            let from = body.cell
            let move_ln = case act.move {
              Stay -> []
              Step(d) -> [
                sm.Line(
                  to_grid_cell(from),
                  to_grid_cell(geometry.step_cell(from, d)),
                  hex,
                  0.55,
                ),
              ]
            }
            let aim_ln = case act.attack {
              NoAttack -> []
              Target(t) ->
                case list.find(agents, fn(a) { a.id == t }) {
                  Error(_) -> []
                  Ok(tg) -> [
                    sm.Line(
                      to_grid_cell(from),
                      to_grid_cell(tg.cell),
                      hex,
                      0.78,
                    ),
                  ]
                }
            }
            list.append(move_ln, aim_ln)
          }
        }
    }
  })
}

fn player_selectables(
  agents: List(AgentBody),
  escaped: List(PlayerId),
) -> List(sm.Selectable) {
  list.filter_map(agents, fn(a) {
    case a.hp > 0 && !list.contains(escaped, a.id) {
      False -> Error(Nil)
      True -> {
        let i = geometry.id_int(a.id)
        Ok(
          sm.Selectable(
            id: int.to_string(i),
            position: to_grid_cell(a.cell),
            color: player_fill_hex(i),
            opacity: 0.95,
            style: sm.Square,
          ),
        )
      }
    }
  })
}

fn player_fill_hex(pid: Int) -> String {
  case pid {
    0 -> "#fbbf24"
    1 -> "#38bdf8"
    2 -> "#e879f9"
    3 -> "#a3e635"
    _ -> "#a3a3a3"
  }
}

fn list_at(xs: List(Bool), i: Int) -> Bool {
  case list.drop(xs, i) {
    [] -> False
    [f, ..] -> f
  }
}
