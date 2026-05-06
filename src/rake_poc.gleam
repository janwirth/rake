import escape_arena/app
import escape_arena/logic
import hot_skeleton

pub fn main() -> Nil {
  hot_skeleton.start(app.component, logic.dev_rerender_message)
}
