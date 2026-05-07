import escape_arena/types.{type AgentClass, Assassin, Scout, Tank}

pub type ClassStats {
  ClassStats(
    max_hp: Int,
    detection_range: Int,
    attack_range: Int,
    attack_damage: Int,
    move_steps: Int,
  )
}

pub fn stats(c: AgentClass) -> ClassStats {
  case c {
    Scout ->
      ClassStats(
        max_hp: 10,
        detection_range: 48,
        attack_range: 6,
        attack_damage: 1,
        move_steps: 3,
      )
    Tank ->
      ClassStats(
        max_hp: 16,
        detection_range: 18,
        attack_range: 10,
        attack_damage: 1,
        move_steps: 2,
      )
    Assassin ->
      ClassStats(
        max_hp: 8,
        detection_range: 34,
        attack_range: 3,
        attack_damage: 7,
        move_steps: 2,
      )
  }
}

pub fn class_title(c: AgentClass) -> String {
  case c {
    Scout -> "Scout"
    Tank -> "Tank"
    Assassin -> "Assassin"
  }
}

pub fn class_motto(c: AgentClass) -> String {
  case c {
    Scout -> "avoidant"
    Tank -> "stoic"
    Assassin -> "aggressive"
  }
}
