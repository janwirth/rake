import escape_arena/arena_map_features
import escape_arena/class_profile as class_profile
import escape_arena/geometry
import escape_arena/naive_ai
import escape_arena/players_config
import escape_arena/pipeline
import escape_arena/rejoin
import escape_arena/sensor
import escape_arena/state as sim
import escape_arena/types.{
  type AgentAction, type AgentSensorFrame, type AttackIntent,
  type DecisionState, type Dir8, type MoveIntent, type PlayerId, AgentAction,
  DecisionState, E, N, NE, NW, NoAttack, PlayerId as Pid, S, SE, SW, Stay,
  Step, Target, W, extraction_objective_owner,
}
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/order
import gleam/io
import gleam/erlang/process
import lustre/attribute
import lustre/effect.{type Effect, from, none}
import lustre/element.{type Element, fragment, map}
import lustre/element/html
import lustre/event
import map_renderer/project as sg_project
import map_renderer/types as mr_types
import map_renderer/view as sg_view

pub type Model {
  Model(
    sim: sim.SimState,
    decisions: DecisionState,
    viz_r10: List(Bool),
    viz_r30: List(Bool),
    selected: PlayerId,
    /// 0 = off; otherwise simulation steps per second when autoplay runs.
    autoplay_ticks_per_sec: Int,
    /// Bumps when autoplay is (re)started so duplicate timers from repeated clicks are ignored.
    autoplay_generation: Int,
  )
}

pub opaque type Message {
  UserClickedStep
  UserClickedReset
  AutoplayTick(Int)
  UserSetAutoplaySpeed(Int)
  UserSelectedPlayer(PlayerId)
  UserStrategyMapPicked(String)
  UserToggledR10(PlayerId)
  UserToggledR30(PlayerId)
  UserPickedMove(PlayerId, MoveIntent)
  UserPickedAttack(PlayerId, AttackIntent)
  DevRerenderView
  RejoinTick
}

pub fn dev_rerender_message() -> Message {
  DevRerenderView
}

pub fn init(_: Nil) -> #(Model, Effect(Message)) {
  io.println("[rake_poc] logic.init: start")
  let roster = players_config.load_roster()
  let sim = sim.initial_sim(roster)
  io.println("[rake_poc] logic.init: ai_decisions()…")
  let decisions = ai_decisions(sim)
  io.println("[rake_poc] logic.init: complete (model ready)")
  let viz = list.repeat(False, rejoin.max_players_on_map)
  #(
    Model(
      sim:,
      decisions:,
      viz_r10: viz,
      viz_r30: viz,
      selected: case sim.roster {
        [first, ..] -> first.id
        [] -> Pid(0)
      },
      autoplay_ticks_per_sec: 0,
      autoplay_generation: 0,
    ),
    schedule_rejoin_tick(),
  )
}

fn ai_decisions(sim: sim.SimState) -> DecisionState {
  let batch =
    sensor.sensor_batch(
      sim.snapshot,
      sim.escaped,
      sim.headings,
      sim.roster_player_ids(sim.roster),
    )
  naive_ai.decisions_from_frames(
    sim.snapshot,
    sim.escaped,
    batch.frames,
    sim.roster,
  )
}

fn schedule_rejoin_tick() -> Effect(Message) {
  from(fn(dispatch) {
    let _ =
      process.spawn_unlinked(fn() {
        process.sleep(rejoin.rejoin_tick_ms)
        dispatch(RejoinTick)
      })
    Nil
  })
}

fn schedule_autoplay_tick(ticks_per_sec: Int, generation: Int) -> Effect(Message) {
  case ticks_per_sec > 0 {
    False -> none()
    True -> {
      let ms = int.max(1, 1000 / ticks_per_sec)
      from(fn(dispatch) {
        let _ =
          process.spawn_unlinked(fn() {
            process.sleep(ms)
            dispatch(AutoplayTick(generation))
          })
        Nil
      })
    }
  }
}

fn advance_step(model: Model) -> Model {
  let sim = pipeline.step(model.sim, model.decisions)
  Model(..model, sim:, decisions: ai_decisions(sim))
  |> normalize_selection
}

pub fn update(model: Model, message: Message) -> #(Model, Effect(Message)) {
  case message {
    DevRerenderView -> #(model, none())
    UserClickedReset -> init(Nil)
    RejoinTick -> {
      let sim2 = rejoin.try_timed_join(model.sim)
      let m =
        Model(..model, sim: sim2, decisions: ai_decisions(sim2))
        |> normalize_selection
      #(m, schedule_rejoin_tick())
    }
    AutoplayTick(gen) ->
      case model.autoplay_ticks_per_sec {
        0 -> #(model, none())
        _ ->
          case gen == model.autoplay_generation {
            False -> #(model, none())
            True -> {
              let m = advance_step(model)
              #(
                m,
                schedule_autoplay_tick(m.autoplay_ticks_per_sec, gen),
              )
            }
          }
      }
    UserSetAutoplaySpeed(rate) -> {
      let gen = model.autoplay_generation + 1
      case rate {
        0 -> #(
          Model(
            ..model,
            autoplay_ticks_per_sec: 0,
            autoplay_generation: gen,
          ),
          none(),
        )
        _ -> {
          let m =
            Model(
              ..model,
              autoplay_ticks_per_sec: rate,
              autoplay_generation: gen,
            )
          #(m, schedule_autoplay_tick(rate, gen))
        }
      }
    }
    UserClickedStep -> #(advance_step(model), none())
    UserSelectedPlayer(id) ->
      case selectable_player(model, id) {
        True -> #(Model(..model, selected: id), none())
        False -> #(model, none())
      }
    UserStrategyMapPicked(s) ->
      case int.parse(s) {
        Ok(i) ->
          case i >= 0 && i < rejoin.max_players_on_map {
            True -> {
              let id = Pid(i)
              case selectable_player(model, id) {
                True -> #(Model(..model, selected: id), none())
                False -> #(model, none())
              }
            }
            False -> #(model, none())
          }
        Error(Nil) -> #(model, none())
      }
    UserToggledR10(id) -> #(
      Model(..model, viz_r10: toggle_viz(model.viz_r10, id)),
      none(),
    )
    UserToggledR30(id) -> #(
      Model(..model, viz_r30: toggle_viz(model.viz_r30, id)),
      none(),
    )
    UserPickedMove(id, m) -> #(
      Model(
        ..model,
        decisions: map_decisions(model.decisions, id, fn(a) {
          AgentAction(..a, move: m)
        }),
      ),
      none(),
    )
    UserPickedAttack(id, atk) -> #(
      Model(
        ..model,
        decisions: map_decisions(model.decisions, id, fn(a) {
          AgentAction(..a, attack: atk)
        }),
      ),
      none(),
    )
  }
}

fn toggle_viz(xs: List(Bool), id: PlayerId) -> List(Bool) {
  let idx = geometry.id_int(id)
  list.index_map(xs, fn(on, ix) {
    case ix == idx {
      True -> !on
      False -> on
    }
  })
}

fn map_decisions(
  d: DecisionState,
  id: PlayerId,
  f: fn(AgentAction) -> AgentAction,
) -> DecisionState {
  DecisionState(
    by_agent: list.map(d.by_agent, fn(pair) {
      let #(pid, act) = pair
      case pid == id {
        True -> #(pid, f(act))
        False -> pair
      }
    }),
  )
}

fn selectable_player(model: Model, id: PlayerId) -> Bool {
  case list.find(model.sim.snapshot.agents, fn(a) { a.id == id }) {
    Error(_) -> False
    Ok(a) -> a.hp > 0 && !escaped_p(model, id)
  }
}

fn normalize_selection(model: Model) -> Model {
  case selectable_player(model, model.selected) {
    True -> model
    False ->
      case first_selectable_player(model) {
        Error(_) -> model
        Ok(id) -> Model(..model, selected: id)
      }
  }
}

fn first_selectable_player(model: Model) -> Result(PlayerId, Nil) {
  let living =
    list.filter(model.sim.snapshot.agents, fn(a) {
      a.hp > 0 && !escaped_p(model, a.id)
    })
  let sorted =
    list.sort(living, fn(a, b) { geometry.compare_player_id(a.id, b.id) })
  case list.first(sorted) {
    Error(_) -> Error(Nil)
    Ok(a) -> Ok(a.id)
  }
}

fn player_selected(model: Model, id: PlayerId) -> Bool {
  geometry.compare_player_id(model.selected, id) == order.Eq
}

pub fn view(model: Model) -> Element(Message) {
  fragment([
    html.div(
      [
        attribute.class(
          "min-h-screen font-mono text-[11px] text-neutral-100 bg-neutral-950 px-2 py-2 pb-8",
        ),
      ],
      [
        html.div(
          [
            attribute.class(
              "text-sm font-medium tracking-tight text-neutral-50",
            ),
          ],
          [
            html.text("Escape Arena · step "),
            html.text(int.to_string(model.sim.snapshot.step_index)),
          ],
        ),
        html.div([attribute.class("text-[10px] text-neutral-500")], [
          html.text(
            "Map: grid compass (N = −y). Visible/incoming @dir = bearing from your cell. Selected token = white tile + id. ",
          ),
        ]),
        map_and_sidebar(model),
      ],
    ),
    html.div(
      [attribute.class("fixed bottom-3 right-3 z-50 flex flex-col items-end gap-2")],
      [step_ctrl(model), autoplay_ctrl(model)],
    ),
  ])
}

fn step_ctrl(_model: Model) -> Element(Message) {
  let btn_class =
    "rounded-sm border border-neutral-600 bg-neutral-900 px-2 py-1 text-neutral-100 hover:opacity-80"
  html.div([attribute.class("flex items-center gap-2")], [
    html.button(
      [
        event.on_click(UserClickedStep),
        attribute.class(btn_class <> " disabled:cursor-not-allowed disabled:opacity-40"),
      ],
      [html.text("Step")],
    ),
    html.button(
      [event.on_click(UserClickedReset), attribute.class(btn_class)],
      [html.text("Reset")],
    ),
  ])
}

fn autoplay_ctrl(model: Model) -> Element(Message) {
  let now =
    case model.autoplay_ticks_per_sec {
      0 -> "off"
      n -> int.to_string(n) <> "/s"
    }
  html.div([attribute.class("flex flex-col items-end gap-0.5")], [
    html.span([attribute.class("text-[10px] text-neutral-500")], [
      html.text("autoplay: " <> now),
    ]),
    html.div([attribute.class("flex flex-wrap items-center justify-end gap-1")], [
      autoplay_speed_btn(model, 0, "off"),
      autoplay_speed_btn(model, 1, "1"),
      autoplay_speed_btn(model, 3, "3"),
      autoplay_speed_btn(model, 10, "10"),
    ]),
  ])
}

fn autoplay_speed_btn(model: Model, tps: Int, label: String) -> Element(Message) {
  html.button(
    [
      event.on_click(UserSetAutoplaySpeed(tps)),
      attribute.class(
        option_btn_class(
          model.autoplay_ticks_per_sec == tps,
          "rounded-sm border border-neutral-600 px-1.5 py-0.5 text-[10px] tabular-nums ",
        ),
      ),
    ],
    [html.text(label)],
  )
}

fn map_and_sidebar(model: Model) -> Element(Message) {
  html.div(
    [attribute.class("mt-2 flex flex-wrap items-start gap-3")],
    [map_block(model), selected_player_sidebar(model)],
  )
}

fn roster_display_name(model: Model, id: PlayerId) -> String {
  case list.find(model.sim.roster, fn(r) { r.id == id }) {
    Ok(r) -> r.display_name
    Error(_) -> "P" <> int.to_string(geometry.id_int(id))
  }
}

fn score_for_player(s: sim.SimState, id: PlayerId) -> Int {
  case dict.get(s.scores, id) {
    Ok(n) -> n
    Error(_) -> 0
  }
}

fn leaderboard_ranked(model: Model) -> List(#(PlayerId, Int)) {
  let ids = sim.roster_player_ids(model.sim.roster)
  let pairs = list.map(ids, fn(pi) { #(pi, score_for_player(model.sim, pi)) })
  list.sort(pairs, fn(a, b) {
    case int.compare(b.1, a.1) {
      order.Lt -> order.Lt
      order.Gt -> order.Gt
      order.Eq -> geometry.compare_player_id(a.0, b.0)
    }
  })
}

fn leaderboard_panel(model: Model) -> Element(Message) {
  html.div(
    [
      attribute.class(
        "mb-1 flex flex-col gap-0.5 border-b border-neutral-800 pb-2",
      ),
    ],
    [
      html.div(
        [attribute.class("text-[10px] text-neutral-500")],
        [html.text("leaderboard")],
      ),
      fragment(
        list.index_map(leaderboard_ranked(model), fn(entry, rank) {
          let #(id, sc) = entry
          let i = geometry.id_int(id)
          html.div(
            [
              attribute.class(
                "flex items-center gap-1.5 text-[11px] tabular-nums",
              ),
            ],
            [
              html.span(
                [attribute.class("w-3 shrink-0 text-neutral-500")],
                [html.text(int.to_string(rank + 1))],
              ),
              player_swatch_small(i),
              html.span(
                [attribute.class("min-w-0 truncate")],
                [html.text(roster_display_name(model, id))],
              ),
              html.span(
                [attribute.class("shrink-0 text-neutral-500")],
                [html.text("P" <> int.to_string(i))],
              ),
              html.span(
                [attribute.class("ml-auto text-neutral-300")],
                [html.text(int.to_string(sc))],
              ),
            ],
          )
        }),
      ),
    ],
  )
}

fn map_block(model: Model) -> Element(Message) {
  let feat =
    arena_map_features.arena_features(
      model.sim.snapshot,
      model.sim.escaped,
      model.decisions,
      model.viz_r10,
      model.viz_r30,
      model.selected,
      sim.arena_width,
      sim.arena_height,
    )
  let proj = sg_project.project(feat, sim.arena_width, sim.arena_height)
  html.div(
    [
      attribute.class("relative max-w-full overflow-auto rounded-sm"),
    ],
    [
      map(sg_view.map_view(proj), fn(m) {
        case m {
          mr_types.FeatureClicked(id) -> UserStrategyMapPicked(id)
        }
      }),
    ],
  )
}

fn selected_player_sidebar(model: Model) -> Element(Message) {
  html.div(
    [
      attribute.class(
        "flex min-w-[10.5rem] max-w-[52rem] shrink-0 flex-col gap-2 pt-0.5",
      ),
    ],
    [
      leaderboard_panel(model),
      roster_picker(model),
      fragment(
        list.index_map(current_frames(model), fn(pair, ix) {
          let #(id, frame) = pair
          let sep = case ix {
            0 -> ""
            _ -> "border-t border-neutral-800 pt-2 mt-1 "
          }
          html.div(
            [attribute.class(sep <> "flex flex-col gap-1")],
            [agent_strip(model, id, frame)],
          )
        }),
      ),
    ],
  )
}

fn option_btn_class(selected: Bool, extra: String) -> String {
  let state = case selected {
    True -> "bg-white text-black hover:opacity-90 "
    False -> "text-neutral-200 hover:opacity-70 "
  }
  extra <> state
}

fn roster_picker(model: Model) -> Element(Message) {
  html.div([attribute.class("flex flex-wrap gap-1")], [
    html.span([attribute.class("text-neutral-500 shrink-0")], [html.text("P")]),
    fragment(
      list.map(current_frames(model), fn(pair) {
        let #(id, _frame) = pair
        let i = geometry.id_int(id)
        let ok = selectable_player(model, id)
        html.button(
          [
            event.on_click(UserSelectedPlayer(id)),
            attribute.disabled(!ok),
            attribute.class(
              option_btn_class(
                player_selected(model, id),
                "flex items-center gap-1 rounded-sm px-1.5 py-0.5 disabled:opacity-30 disabled:cursor-not-allowed ",
              ),
            ),
          ],
          [player_swatch_small(i), html.text(int.to_string(i))],
        )
      }),
    ),
  ])
}

fn player_cell_class(pid: Int) -> String {
  case pid {
    0 -> "bg-amber-400"
    1 -> "bg-sky-400"
    2 -> "bg-fuchsia-400"
    3 -> "bg-lime-400"
    4 -> "bg-rose-400"
    _ -> "bg-neutral-500"
  }
}

fn player_swatch_small(pid: Int) -> Element(Message) {
  html.div(
    [
      attribute.class(
        "h-2 w-2 shrink-0 rounded-[1px] " <> player_cell_class(pid),
      ),
    ],
    [],
  )
}

fn player_swatch_header(pid: Int) -> Element(Message) {
  html.div(
    [
      attribute.class(
        "h-2.5 w-2.5 shrink-0 rounded-sm " <> player_cell_class(pid),
      ),
    ],
    [],
  )
}

fn escaped_p(model: Model, id: PlayerId) -> Bool {
  list.contains(model.sim.escaped, id)
}

fn hp_bar(hp: Int, max_hp: Int) -> Element(Message) {
  let cap = int.max(1, max_hp)
  let pct = int.min(100, int.max(0, hp * 100 / cap))
  let pct_str = int.to_string(pct) <> "%"
  html.div([attribute.class("flex flex-col gap-0.5")], [
    html.div([attribute.class("text-neutral-500 text-[10px]")], [
      html.text("hp"),
    ]),
    html.div([attribute.class("flex items-center gap-2")], [
      html.div(
        [
          attribute.class(
            "h-1.5 flex-1 min-w-0 rounded-sm border border-neutral-600 overflow-hidden",
          ),
        ],
        [
          html.div(
            [
              attribute.class("h-full rounded-[1px] bg-neutral-100"),
              attribute.attribute("style", "width: " <> pct_str),
            ],
            [],
          ),
        ],
      ),
      html.span(
        [attribute.class("text-neutral-400 tabular-nums shrink-0 text-[10px]")],
        [
          html.text(int.to_string(hp) <> "/" <> int.to_string(cap)),
        ],
      ),
    ]),
  ])
}

fn agent_strip(
  model: Model,
  id: PlayerId,
  frame: AgentSensorFrame,
) -> Element(Message) {
  let assert Ok(act) = list.key_find(in: model.decisions.by_agent, find: id)
  let i = geometry.id_int(id)
  let r10 = list_at(model.viz_r10, i)
  let r30 = list_at(model.viz_r30, i)
  html.div([attribute.class("flex flex-col gap-2")], [
    html.div(
      [attribute.class("flex flex-wrap items-start gap-x-4 gap-y-1")],
      [
        html.div(
          [attribute.class("flex items-center gap-2 text-neutral-300 shrink-0")],
          [
            player_swatch_header(i),
            html.div([attribute.class("flex flex-col leading-tight")], [
              html.text("P" <> int.to_string(i)),
              html.span([attribute.class("text-neutral-500 text-[10px]")], [
                html.text(
                  class_profile.class_title(frame.agent_class)
                  <> " · "
                  <> class_profile.class_motto(frame.agent_class),
                ),
              ]),
            ]),
          ],
        ),
        html.div([attribute.class("w-28 shrink-0")], [
          hp_bar(frame.hp, frame.max_hp),
        ]),
        html.div(
          [attribute.class("flex flex-col gap-0.5 text-neutral-300 text-[10px]")],
          [
            html.text("res " <> int.to_string(frame.resources_carried)),
            html.text(
              "cell "
              <> int.to_string(frame.cell.x)
              <> ","
              <> int.to_string(frame.cell.y),
            ),
            html.text("hd " <> dir8_str(frame.heading)),
            case escaped_p(model, id) {
              True ->
                html.div([attribute.class("text-neutral-500")], [
                  html.text("escaped"),
                ])
              False -> html.div([], [])
            },
          ],
        ),
      ],
    ),
    html.div(
      [attribute.class("flex flex-wrap items-start gap-x-4 gap-y-2")],
      [
        html.div([attribute.class("flex flex-col gap-0.5 shrink-0")], [
          html.div([attribute.class("text-neutral-500 text-[10px]")], [
            html.text("rings"),
          ]),
          html.div([attribute.class("flex flex-wrap gap-1 items-center")], [
            tiny_btn(
              "≤" <> int.to_string(frame.attack_range),
              UserToggledR10(id),
              r10,
            ),
            tiny_btn(
              "≤" <> int.to_string(frame.detection_range),
              UserToggledR30(id),
              r30,
            ),
          ]),
        ]),
        html.div([attribute.class("flex flex-col gap-0.5 shrink-0")], [
          html.div([attribute.class("text-neutral-500 text-[10px]")], [
            html.text("move"),
          ]),
          html.div([], [move_pad(id, act.move, frame)]),
        ]),
        html.div([attribute.class("shrink-0")], [
          attack_pick(id, act.attack, frame),
        ]),
      ],
    ),
    sensor_pre(frame),
  ])
}

fn tiny_btn(label: String, msg: Message, on: Bool) -> Element(Message) {
  html.button(
    [
      event.on_click(msg),
      attribute.class(
        option_btn_class(on, "rounded-sm px-1 py-0.5 "),
      ),
    ],
    [html.text(label)],
  )
}

fn move_pad(
  id: PlayerId,
  sel: MoveIntent,
  frame: AgentSensorFrame,
) -> Element(Message) {
  html.div([attribute.class("inline-grid grid-cols-3 gap-0.5 text-center")], [
    dir_btn(id, NW, sel, frame),
    dir_btn(id, N, sel, frame),
    dir_btn(id, NE, sel, frame),
    dir_btn(id, W, sel, frame),
    stay_btn(id, sel),
    dir_btn(id, E, sel, frame),
    dir_btn(id, SW, sel, frame),
    dir_btn(id, S, sel, frame),
    dir_btn(id, SE, sel, frame),
  ])
}

fn stay_btn(id: PlayerId, sel: MoveIntent) -> Element(Message) {
  let on = case sel {
    Stay -> True
    Step(_) -> False
  }
  html.button(
    [
      event.on_click(UserPickedMove(id, Stay)),
      attribute.class(
        option_btn_class(on, "rounded-sm px-1 py-0.5 min-w-[1.5rem] "),
      ),
    ],
    [html.text("·")],
  )
}

fn dir_btn(
  id: PlayerId,
  d: Dir8,
  sel: MoveIntent,
  frame: AgentSensorFrame,
) -> Element(Message) {
  let ok = list.contains(frame.valid_moves, d)
  let on = case sel {
    Step(sd) -> sd == d
    Stay -> False
  }
  html.button(
    [
      event.on_click(UserPickedMove(id, Step(d))),
      attribute.disabled(!ok),
      attribute.class(
        option_btn_class(on, "rounded-sm px-1 py-0.5 min-w-[1.5rem] ")
        <> " disabled:opacity-30 disabled:cursor-not-allowed",
      ),
    ],
    [html.text(dir8_str(d))],
  )
}

fn attack_pick(
  id: PlayerId,
  sel: AttackIntent,
  frame: AgentSensorFrame,
) -> Element(Message) {
  let decline_on = case sel {
    NoAttack -> True
    Target(_) -> False
  }
  html.div([attribute.class("flex flex-col gap-0.5")], [
    html.div([attribute.class("text-neutral-500 text-[10px]")], [
      html.text("attack"),
    ]),
    html.div([attribute.class("flex flex-col gap-0.5 items-start")], [
      html.button(
        [
          event.on_click(UserPickedAttack(id, NoAttack)),
          attribute.class(
            option_btn_class(
              decline_on,
              "flex items-center gap-1 rounded-sm px-1 py-0.5 ",
            ),
          ),
        ],
        [html.text("— none")],
      ),
      fragment(
        list.map(frame.valid_attack_targets, fn(t) {
          let tid = geometry.id_int(t)
          let mark = case sel {
            Target(x) -> x == t
            NoAttack -> False
          }
          html.button(
            [
              event.on_click(UserPickedAttack(id, Target(t))),
              attribute.class(
                option_btn_class(
                  mark,
                  "flex items-center gap-1 rounded-sm px-1 py-0.5 ",
                ),
              ),
            ],
            [player_swatch_small(tid), html.text(int.to_string(tid))],
          )
        }),
      ),
    ]),
  ])
}

fn sensor_pre(frame: AgentSensorFrame) -> Element(Message) {
  html.div(
    [attribute.class("flex flex-wrap items-start gap-x-4 gap-y-2 text-[10px]")],
    [
      html.div([attribute.class("flex min-w-[7rem] flex-col gap-1")], [
        html.div([attribute.class("text-neutral-500")], [html.text("resources")]),
        html.div(
          [attribute.class("text-neutral-400 tabular-nums")],
          [html.text("carry " <> int.to_string(frame.resources_carried))],
        ),
        fragment(
          list.map(frame.visible_resource_piles, fn(t) {
            let #(c, amt, d) = t
            html.div(
              [attribute.class("flex items-center gap-1 text-neutral-400")],
              [
                html.div(
                  [
                    attribute.class(
                      "h-2 w-2 shrink-0 rounded-[1px] bg-white opacity-80",
                    ),
                  ],
                  [],
                ),
                html.text(
                  int.to_string(c.x)
                  <> ","
                  <> int.to_string(c.y)
                  <> " ×"
                  <> int.to_string(amt)
                  <> " "
                  <> int.to_string(float.truncate(d)),
                ),
              ],
            )
          }),
        ),
      ]),
      html.div([attribute.class("flex min-w-[7rem] flex-col gap-1")], [
        html.div([attribute.class("text-neutral-500")], [html.text("objectives")]),
        fragment(
          list.map(frame.objectives, fn(o) {
            case o.owner == extraction_objective_owner {
              True ->
                html.div(
                  [attribute.class("flex items-center gap-1 text-neutral-400")],
                  [
                    html.div(
                      [
                        attribute.class(
                          "h-2 w-2 shrink-0 rounded-[1px] bg-white opacity-90",
                        ),
                      ],
                      [],
                    ),
                    html.text(
                      "exit "
                      <> int.to_string(float.truncate(o.distance)),
                    ),
                  ],
                )
              False -> {
                let oid = geometry.id_int(o.owner)
                html.div(
                  [attribute.class("flex items-center gap-1 text-neutral-400")],
                  [
                    player_swatch_small(oid),
                    html.text(
                      "A"
                      <> int.to_string(oid)
                      <> " "
                      <> int.to_string(float.truncate(o.distance)),
                    ),
                  ],
                )
              }
            }
          }),
        ),
      ]),
      html.div([attribute.class("flex min-w-[7rem] flex-col gap-1")], [
        html.div([attribute.class("text-neutral-500")], [html.text("visible")]),
        fragment(
          list.map(frame.visible_enemies, fn(v) {
            let vid = geometry.id_int(v.enemy)
            html.div(
              [attribute.class("flex items-center gap-1 text-neutral-400")],
              [
                player_swatch_small(vid),
                html.text(
                  int.to_string(vid) <> " @" <> dir8_str(v.map_bearing),
                ),
              ],
            )
          }),
        ),
      ]),
      html.div([attribute.class("flex min-w-[7rem] flex-col gap-1")], [
        html.div([attribute.class("text-neutral-500")], [html.text("incoming")]),
        fragment(
          list.map(frame.incoming, fn(i) {
            let fid = geometry.id_int(i.from)
            html.div(
              [attribute.class("flex items-center gap-1 text-neutral-400")],
              [
                player_swatch_small(fid),
                html.text(
                  "<-"
                  <> int.to_string(fid)
                  <> " @"
                  <> dir8_str(i.map_bearing),
                ),
              ],
            )
          }),
        ),
      ]),
    ],
  )
}

fn current_frames(model: Model) -> List(#(PlayerId, AgentSensorFrame)) {
  let batch =
    sensor.sensor_batch(
      model.sim.snapshot,
      model.sim.escaped,
      model.sim.headings,
      sim.roster_player_ids(model.sim.roster),
    )
  batch.frames
}

fn list_at(xs: List(Bool), i: Int) -> Bool {
  case list.drop(xs, i) {
    [] -> False
    [f, ..] -> f
  }
}

fn dir8_str(d: Dir8) -> String {
  case d {
    N -> "N"
    NE -> "NE"
    E -> "E"
    SE -> "SE"
    S -> "S"
    SW -> "SW"
    W -> "W"
    NW -> "NW"
  }
}
