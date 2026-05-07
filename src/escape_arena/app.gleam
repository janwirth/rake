import escape_arena/logic
import gleam/io
import lustre.{type App}

pub fn component() -> App(Nil, logic.Model, logic.Message) {
  io.println("[rake_poc] app.component: building lustre application")
  lustre.application(logic.init, logic.update, logic.view)
}
