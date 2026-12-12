# Particle scenes

Each particle type has a scene in `Particles/Types`. Open a scene in Godot and select its root node to edit its mass, speed (grid cells per tick), size, charge, flavour, colour, and antiparticle flag. The `Sprite2D` child holds its artwork. Size scales both the artwork and collision hitbox.

Emitters and reaction products instantiate these scenes through `particle_catalog.gd`, so changes to their defaults affect newly spawned particles. Speed is configured independently of mass. The family scenes and scripts provide shared behavior, including hadron constituents and gluon trails. Quark colours and supported antiquarks each have their own scene.

## Third generation and Higgs fields

- Tau and antitau have mass 3, speed 1 and a five-grid-tick lifetime.
- Top and bottom quarks have mass 2, speed 1 and a five-grid-tick lifetime. All three colour charges are available. They pass through quarks of their own colour, bounce off differently coloured quarks, and cannot bind into hadrons. Other collisions use the usual mass rules.
- The Higgs has mass 5 and speed 0.5. Its circular field is three tiles across. Moving particles inside travel at 0.5 tiles per tick (including photons, neutrinos and gluon tips); stationary, held and glass-delayed particles remain stationary. Intrinsic speed is preserved. Field membership is sampled at internal simulation-update resolution, including during motion and contact checks; overlapping fields do not stack.
- No particle-particle reactions, reflections, W forces or gluon captures occur inside the field. Captives entering a field are released. The Higgs itself passes through other particles; neither neutrino variant converts it. Building interactions remain normal.
- Decay counts elapsed grid time, including while held or delayed by glass, but pauses in the Higgs field. New unstable particles start at five ticks; transmutation of an unstable particle into another unstable particle preserves its remaining lifetime. Decay creates fresh products.

| Decaying particle | Products |
|---|---|
| Tau | Muon + neutrino + antineutrino |
| Antitau | Antimuon + neutrino + antineutrino |
| Top | Bottom of the same colour + W+ |
| Bottom | Up of the same colour + W- |

### Charged leptons

For opposite-charge charged leptons of generations a and b, annihilate the smaller stack into 2 × min(a,b) photons; retain a lepton of generation |a-b| and the heavier lepton's charge if the difference is nonzero. Electron–positron products retain the existing perpendicular-ray rule. For same-charge leptons of different generations, lower the heavier one by one generation, retain the lighter one, and emit two neutrinos. Equal-charge electrons pass; equal-charge muons and taus bounce.

### Neutrino conversions

Neutrinos invert charged-lepton signs and switch up/down or top/bottom without changing colour. Antineutrinos cycle electron → muon → tau → electron (and their corresponding antiparticles), and cycle each quark's colour red → green → blue → red. Existing pion, baryon, and W-boson conversions are otherwise unchanged outside the Higgs field.
