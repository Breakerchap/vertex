extends RefCounted

# Exact bundled level renames from build-69 to build-70 (chapter rework).
# Never infer aliases from a basename or a chapter prefix: new and custom levels
# must not pick up another level's progress or solutions.
const BUILD_69_PATHS := {
  "res://Levels/1 - Electromagnetism/01 - First Contact.level": "res://Levels/Electromagnetism/01 - First Contact.level",
  "res://Levels/1 - Electromagnetism/02 - Re-route.level": "res://Levels/Electromagnetism/02 - Re-route.level",
  "res://Levels/1 - Electromagnetism/04 - Common Ground.level": "res://Levels/Electromagnetism/04 - Common Ground.level",
  "res://Levels/1 - Electromagnetism/05 - Crossfire.level": "res://Levels/Electromagnetism/05 - Crossfire.level",
  "res://Levels/1 - Electromagnetism/06 - Light Traffic.level": "res://Levels/Electromagnetism/06 - Light Traffic.level",
  "res://Levels/1 - Electromagnetism/07 - To Get To The Other Side.level": "res://Levels/Electromagnetism/07 - To Get To The Other Side.level",
  "res://Levels/1 - Electromagnetism/09 - hole_in_a_wall.level": "res://Levels/Electromagnetism/09 - hole_in_a_wall.level",
  "res://Levels/1 - Electromagnetism/10 - Interweaving.level": "res://Levels/Electromagnetism/10 - Interweaving.level",
  "res://Levels/1 - Electromagnetism/11 - Cardinal Sins.level": "res://Levels/Electromagnetism/11 - Cardinal Sins.level",
  "res://Levels/1 - Electromagnetism/12 - Split Descision.level": "res://Levels/Electromagnetism/12 - Split Descision.level",
  "res://Levels/2 - Chromadynamics/01 - A Strong Bond.level": "res://Levels/Chromadynamics/01 - A Strong Bond.level",
  "res://Levels/2 - Chromadynamics/02 - Colour Theory.level": "res://Levels/Chromadynamics/02 - Colour Theory.level",
  "res://Levels/2 - Chromadynamics/03 - Three's Company.level": "res://Levels/Chromadynamics/03 - Three's Company.level",
  "res://Levels/2 - Chromadynamics/04 - Convergence.level": "res://Levels/Chromadynamics/04 - Convergence.level",
  "res://Levels/2 - Chromadynamics/06 - Chromatic Pairing.level": "res://Levels/Chromadynamics/06 - Chromatic Pairing.level",
  "res://Levels/2 - Chromadynamics/07 - Seperation of Powers.level": "res://Levels/Chromadynamics/07 - Seperation of Powers.level",
  "res://Levels/2 - Chromadynamics/08 - Rejected.level": "res://Levels/Chromadynamics/08 - Rejected.level",
  "res://Levels/2 - Chromadynamics/09 - Colour Chaos.level": "res://Levels/Chromadynamics/09 - Colour Chaos.level",
  "res://Levels/2 - Chromadynamics/10 - Coming Apart.level": "res://Levels/Chromadynamics/10 - Coming Apart.level",
  "res://Levels/2 - Chromadynamics/11 - Musical Chairs.level": "res://Levels/Chromadynamics/11 - Musical Chairs.level",
  "res://Levels/2 - Chromadynamics/12 - Light Matter.level": "res://Levels/Chromadynamics/12 - Light Matter.level",
  "res://Levels/2 - Chromadynamics/13 - Against the Grain.level": "res://Levels/Chromadynamics/13 - Against the Grain.level",
  "res://Levels/2 - Chromadynamics/14 - A Narrow Majority.level": "res://Levels/Chromadynamics/14 - A Narrow Majority.level",
  "res://Levels/2 - Chromadynamics/15 - Different Strokes.level": "res://Levels/Chromadynamics/15 - Different Strokes.level",
  "res://Levels/2 - Chromadynamics/C2 - The Whole Spectrum.level": "res://Levels/Chromadynamics/C2 - The Whole Spectrum.level",
  "res://Levels/3 - Mass and Matter/02 -.level": "res://Levels/Mass and Matter/4 -.level",
  "res://Levels/3 - Mass and Matter/06 - Common Thread.level": "res://Levels/Mass and Matter/06 - Common Thread.level",
  "res://Levels/3 - Mass and Matter/09 - Gated Community.level": "res://Levels/Mass and Matter/Gated Community.level",
  "res://Levels/4 - Weak Interaction/07 -.level": "res://Levels/Weak Interaction/07 -.level",
  "res://Levels/4 - Weak Interaction/09 -.level": "res://Levels/Weak Interaction/09 -.level",
  "res://Levels/4 - Weak Interaction/Escape Route.level": "res://Levels/Weak Interaction/Escape Route.level",
  "res://Levels/5 - GhostParticles/01 - Change of Heart.level": "res://Levels/GhostParticles/01 - Change of Heart.level",
  "res://Levels/5 - GhostParticles/02 - A Lighter Touch.level": "res://Levels/GhostParticles/02 - A Lighter Touch.level",
  "res://Levels/5 - GhostParticles/07 - Upwards Mobility.level": "res://Levels/GhostParticles/07 - Upwards Mobility.level",
  "res://Levels/5 - GhostParticles/09 - Primary Colours.level": "res://Levels/GhostParticles/09 - Primary Colours.level",
  "res://Levels/5 - GhostParticles/10 - Identity Crisis.level": "res://Levels/GhostParticles/10 - Identity Crisis.level",
  "res://Levels/5 - GhostParticles/12 - More Than the Sum.level": "res://Levels/GhostParticles/12 - More Than the Sum.level",
  "res://Levels/5 - GhostParticles/14 -.level": "res://Levels/GhostParticles/14 -.level",
  "res://Levels/7 - Grand Unified Theory/03 - Trojan Horse.level": "res://Levels/Grand Unified Theory/03 - Trojan Horse.level",
  "res://Levels/7 - Grand Unified Theory/04 - Living Mirrors.level": "res://Levels/Grand Unified Theory/04 - Living Mirrors.level",
  "res://Levels/7 - Grand Unified Theory/05 - Bulk Discount.level": "res://Levels/Grand Unified Theory/05 - Bulk Discount.level",
  "res://Levels/7 - Grand Unified Theory/07 - Double Duty.level": "res://Levels/Grand Unified Theory/07 - Double Duty.level",
  "res://Levels/7 - Grand Unified Theory/09 - Fourfold.level": "res://Levels/Grand Unified Theory/09 - Fourfold.level",
  "res://Levels/8 - Non-Standard Model/02 - Eight Ball.level": "res://Levels/Non-Standard Model/02 - Eight Ball.level",
}

static func legacy_path(level_path: String) -> String:
  return BUILD_69_PATHS.get(level_path, "")
