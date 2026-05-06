import escape_arena/types.{
  type ActionModuleInput, type ActionModuleOutput, type AgentAction,
  type AgentSensorFrame, ActionModuleOutput, NoAttack, Stay, Step, Target,
}
import gleam/list

pub fn run(input: ActionModuleInput) -> ActionModuleOutput {
  let perception = input.perception
  let decisions = input.decisions
  let by_agent =
    list.map(decisions.by_agent, fn(pair) {
      let #(id, act) = pair
      let assert Ok(frame) =
        list.find(perception, fn(f: AgentSensorFrame) { f.self == id })
      assert_attack_legal(act, frame)
      assert_move_legal(act, frame)
      #(id, act)
    })
  ActionModuleOutput(by_agent:)
}

fn assert_attack_legal(action: AgentAction, frame: AgentSensorFrame) -> Nil {
  case action.attack {
    NoAttack -> Nil
    Target(pid) -> {
      let ok = list.any(frame.valid_attack_targets, fn(t) { t == pid })
      case ok {
        True -> Nil
        False -> panic as "illegal attack target"
      }
    }
  }
}

fn assert_move_legal(action: AgentAction, frame: AgentSensorFrame) -> Nil {
  case action.move {
    Stay -> Nil
    Step(d) -> {
      let ok = list.any(frame.valid_moves, fn(m) { m == d })
      case ok {
        True -> Nil
        False -> panic as "illegal move direction"
      }
    }
  }
}
