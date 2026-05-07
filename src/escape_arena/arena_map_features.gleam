import escape_arena/class_profile as profile
import escape_arena/geometry
import escape_arena/types.{
  type AgentBody, type Cell, type DecisionState, type Dir8, type PlayerId,
  type ResourcePile, type WorldSnapshot, NoAttack, Stay, Step, Target,
}
import gleam/int
import gleam/list
import gleam/order
import map_preview/examples
import map_renderer/types as sm

pub fn arena_features(
  snapshot: WorldSnapshot,
  escaped: List(PlayerId),
  decisions: DecisionState,
  viz_r10: List(Bool),
  viz_r30: List(Bool),
  selected: PlayerId,
  map_width: Int,
  map_height: Int,
) -> sm.Features {
  let rings =
    list.flatten([
      anchor_rings(snapshot.anchors),
      resource_rings(snapshot.resources),
      corpse_rings(snapshot.agents, escaped),
      sensor_rings(snapshot.agents, escaped, viz_r10, viz_r30),
    ])
  let #(move_guides, aim_attacks) = intent_guides(
    snapshot.agents,
    escaped,
    decisions,
    map_width,
    map_height,
  )
  let selectables = {
    let agents_sel =
      player_selectables(snapshot.agents, escaped, selected)
    let exit_sels = list.map(snapshot.extractions, extraction_selectable)
    let res_sels = list.map(snapshot.resources, resource_selectable)
    list.append(list.append(res_sels, exit_sels), agents_sel)
  }
  sm.Features(
    lines: [],
    attack_lines: aim_attacks,
    guides: move_guides,
    rings:,
    selectables:,
  )
}

fn to_grid_cell(c: Cell) -> sm.Cell {
  sm.Cell(c.x, c.y)
}

fn resource_rings(piles: List(ResourcePile)) -> List(sm.Ring) {
  list.map(piles, fn(p) {
    sm.Ring(
      center: to_grid_cell(p.cell),
      radius_outer: 0.32,
      radius_inner: 0.0,
      color: "#ffffff",
      opacity: 0.35,
    )
  })
}

fn resource_selectable(pile: ResourcePile) -> sm.Selectable {
  sm.Selectable(
    id: "res-" <> int.to_string(pile.cell.x) <> "-" <> int.to_string(pile.cell.y),
    position: to_grid_cell(pile.cell),
    color: "#ffffff",
    opacity: 0.75,
    style: sm.Circle,
    label: int.to_string(pile.amount),
  )
}

fn extraction_selectable(pair: #(PlayerId, Cell)) -> sm.Selectable {
  let #(owner, ext) = pair
  let i = geometry.id_int(owner)
  sm.Selectable(
    id: "extraction-" <> int.to_string(i),
    position: to_grid_cell(ext),
    color: examples.demo_player_color(i),
    opacity: 0.95,
    style: sm.Square,
    label: "E" <> int.to_string(i),
  )
}

fn anchor_rings(anchors: List(#(PlayerId, Cell))) -> List(sm.Ring) {
  list.map(anchors, fn(pair) {
    let #(owner, c) = pair
    let oid = geometry.id_int(owner)
    let fill = examples.demo_player_color(oid)
    sm.Ring(
      center: to_grid_cell(c),
      radius_outer: 0.38,
      radius_inner: 0.0,
      color: fill,
      opacity: 0.2,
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
            radius_outer: 0.42,
            radius_inner: 0.18,
            color: examples.demo_player_color(geometry.id_int(a.id)),
            opacity: 0.45,
          ),
        )
    }
  })
}

/// Half-width of the annulus in grid units (sensor / attack range outlines).
const range_band_half_width: Float = 0.42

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
        let hex = examples.demo_player_color(i)
        let st = profile.stats(a.class)
        let r30_op = case list_at(viz_r30, i) {
          True -> 0.22
          False -> 0.11
        }
        let r10_op = case list_at(viz_r10, i) {
          True -> 0.38
          False -> 0.18
        }
        [
          range_outline_ring(c, int.to_float(st.detection_range), hex, r30_op),
          range_outline_ring(c, int.to_float(st.attack_range), hex, r10_op),
        ]
      }
    }
  })
}

/// Euclidean band around `radius` (game uses floor(dist) ≤ radius for sensors / attack).
fn range_outline_ring(
  center: sm.Cell,
  radius: Float,
  color: String,
  opacity: Float,
) -> sm.Ring {
  let ro = radius +. range_band_half_width
  let ri = radius -. range_band_half_width
  let inner = case ri >. 0.12 {
    True -> ri
    False -> 0.12
  }
  sm.Ring(center, ro, inner, color, opacity)
}

const move_guide_length: Int = 5

fn intent_guides(
  agents: List(AgentBody),
  escaped: List(PlayerId),
  decisions: DecisionState,
  map_width: Int,
  map_height: Int,
) -> #(List(sm.Line), List(sm.AttackLine)) {
  list.fold(decisions.by_agent, #([], []), fn(acc, pair) {
    let #(pid, act) = pair
    let #(lines_acc, attacks_acc) = acc
    case list.find(agents, fn(a) { a.id == pid }) {
      Error(_) -> acc
      Ok(body) ->
        case body.hp > 0 && !list.contains(escaped, pid) {
          False -> acc
          True -> {
            let i = geometry.id_int(pid)
            let hex = examples.demo_player_color(i)
            let from = body.cell
            let move_ln = case act.move {
              Stay -> []
              Step(d) -> [
                sm.Line(
                  to_grid_cell(from),
                  to_grid_cell(move_line_end(
                    from,
                    d,
                    move_guide_length,
                    map_width,
                    map_height,
                  )),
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
                    examples.aim_attack_mark(
                      to_grid_cell(from),
                      to_grid_cell(tg.cell),
                      hex,
                    ),
                  ]
                }
            }
            #(
              list.append(lines_acc, move_ln),
              list.append(attacks_acc, aim_ln),
            )
          }
        }
    }
  })
}

fn move_line_end(
  from: Cell,
  dir: Dir8,
  max_steps: Int,
  map_width: Int,
  map_height: Int,
) -> Cell {
  move_line_end_acc(dir, max_steps, from, 0, map_width, map_height)
}

fn move_line_end_acc(
  dir: Dir8,
  remaining: Int,
  cur: Cell,
  taken: Int,
  map_width: Int,
  map_height: Int,
) -> Cell {
  case taken >= remaining {
    True -> cur
    False -> {
      let next = geometry.step_cell(cur, dir)
      case cell_in_map(next, map_width, map_height) {
        True -> move_line_end_acc(dir, remaining, next, taken + 1, map_width, map_height)
        False -> cur
      }
    }
  }
}

fn cell_in_map(c: Cell, w: Int, h: Int) -> Bool {
  c.x >= 0 && c.y >= 0 && c.x < w && c.y < h
}

fn player_selectables(
  agents: List(AgentBody),
  escaped: List(PlayerId),
  selected: PlayerId,
) -> List(sm.Selectable) {
  list.filter_map(agents, fn(a) {
    case list.contains(escaped, a.id) {
      True -> Error(Nil)
      False -> {
        let i = geometry.id_int(a.id)
        let is_pick =
          a.hp > 0 && geometry.compare_player_id(a.id, selected) == order.Eq
        let #(opacity, style, color, label) = case is_pick {
          True -> #(1.0, sm.Square, "#ffffff", int.to_string(i))
          False ->
            case a.hp > 0 {
              True -> #(
                0.95,
                sm.Circle,
                examples.demo_player_color(i),
                "",
              )
              False -> #(
                0.48,
                sm.Square,
                examples.demo_player_color(i),
                "",
              )
            }
        }
        Ok(
          sm.Selectable(
            id: int.to_string(i),
            position: to_grid_cell(a.cell),
            color:,
            opacity:,
            style:,
            label:,
          ),
        )
      }
    }
  })
}

fn list_at(xs: List(Bool), i: Int) -> Bool {
  case list.drop(xs, i) {
    [] -> False
    [f, ..] -> f
  }
}
