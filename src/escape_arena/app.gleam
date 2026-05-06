import escape_arena/logic
import lustre.{type App}

pub fn component() -> App(Nil, logic.Model, logic.Message) {
  lustre.application(logic.init, logic.update, logic.view)
}
