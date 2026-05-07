import escape_arena/app
import escape_arena/logic
import hot_skeleton
import gleam/io

pub fn main() -> Nil {
  io.println("[rake_poc] main: entered")
  io.println("[rake_poc] main: starting hot_skeleton (HTTP server; init runs inside)…")
  hot_skeleton.start(app.component, logic.dev_rerender_message)
}
