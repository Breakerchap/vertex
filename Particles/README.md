# Particle scenes

Each particle type has a scene in `Particles/Types`. Open a scene in Godot and select its root node to edit its mass, speed (grid cells per tick), size, charge, flavour, colour, and antiparticle flag. The `Sprite2D` child holds its artwork. Size scales both the artwork and collision hitbox.

Emitters and reaction products instantiate these scenes through `particle_catalog.gd`, so changes to their defaults affect newly spawned particles. Speed is configured independently of mass. The family scenes and scripts provide shared behavior, including hadron constituents and gluon trails. Quark colours and supported antiquarks each have their own scene.

## Third generation and Higgs fields

- Tau and antitau have mass 3, speed 1 and a five-grid-tick lifetime.
- Top and bottom quarks have mass 3, speed 1 and a five-grid-tick lifetime. All three colour charges are available. They pass through quarks of their own colour and cannot form pions; they can complete ordinary baryons by decaying during fusion. Different-colour quarks of opposite up/down type exchange flavour if at least one is heavy (see below). All other collisions use the ordinary mass rules: equal masses bounce; the lighter particle is consumed when masses differ, leaving the heavier particle's motion unchanged.
- The Higgs has mass 5 and speed 0.5. Its circular field is three tiles across. Moving particles inside travel at 0.5 tiles per tick (including photons, neutrinos and gluon tips); stationary, held and glass-delayed particles remain stationary. Intrinsic speed is preserved. Field membership is sampled at internal simulation-update resolution, including during motion and contact checks; overlapping fields do not stack.
- No particle-particle reactions, reflections, W forces or gluon captures occur inside the field. Captives entering a field are released. The Higgs itself passes through other particles; neither neutrino variant converts it. Building interactions remain normal.
- Decay counts elapsed grid time, including while held or delayed by glass, but pauses in the Higgs field. New unstable particles start at five ticks; transmutation of an unstable particle into another unstable particle preserves its remaining lifetime. Decay creates fresh products.

| Decaying particle | Products |
|---|---|
| Tau | Muon + 2 neutrinos |
| Antitau | Antimuon + 2 antineutrinos |
| Top | Up of the same colour + positron |
| Bottom | Down of the same colour + electron |

Tau decay sends the muon forward and the two neutrinos in opposite directions exactly perpendicular to the parent heading. Both neutrinos have zero forward velocity component and travel at 1.5 tiles per tick. A stationary parent uses the same deterministic east/west reference axis as other group reactions.

### Mass hierarchy

| Mass | Particles |
|---|---|
| 0 | Photon, neutrino, antineutrino, gluon |
| 1 | Electron, positron |
| 2 | Up/down quarks, muon, antimuon |
| 3 | Pions, tau, antitau, top/bottom quarks |
| 4 | Baryons |
| 5 | W/Z and Higgs bosons |

Special particle interactions take precedence over the standard mass rules.

### Heavy quark flavour exchange

For different-colour quarks of the same matter/antimatter status:

| | Up | Down | Top | Bottom |
|---|---|---|---|---|
| Up | π⁺ | π⁰ | Standard | Exchange |
| Down | π⁰ | π⁻ | Exchange | Standard |
| Top | Standard | Exchange | Standard | Exchange |
| Bottom | Exchange | Standard | Exchange | Standard |

The pion entries apply to ordinary matter only. For the three exchange reactions, both particles switch between up-type and down-type within their original generation: top + down → bottom + up; bottom + up → top + down; top + bottom → bottom + top. Each retains its colour, matter/antimatter status, motion and remaining decay time. Products pass through each other without triggering another exchange during the same contact. Same-colour quarks pass through unchanged; mixed matter/antimatter contacts retain their existing rules. The Higgs field suppresses exchange like other reactions.

### Heavy-quark baryon fusion

Three matter quarks with distinct red, green and blue colours may form a baryon, including any mixture of up, down, top and bottom. A top becomes an up and emits a positron; a bottom becomes a down and emits an electron. For example, top + up + down → proton + positron, and bottom + bottom + down → delta minus + 2 electrons. A heavy quark can also complete a pion of the other two colours. Three-quark fusion takes precedence over pairwise flavour exchange at a simultaneous contact; heavy-quark pairs otherwise retain their existing rules and do not form pions. The baryon keeps only light constituents and follows the existing fusion momentum rule. Emitted leptons travel at one tile per tick on distinct perpendicular rays, with a third lepton travelling backwards if needed. Balanced fusion uses the collision axis, or east if that axis is zero.

### Charged leptons

For opposite-charge charged leptons of generations a and b, annihilate the smaller stack into 2 × min(a,b) photons; retain a lepton of generation |a-b| and the heavier lepton's charge if the difference is nonzero. Electron–positron products retain the existing perpendicular-ray rule. For same-charge leptons of different generations, lower the heavier one by one generation, retain the lighter one, and emit two neutrinos in opposite directions perpendicular to the combined incoming momentum (relative collision axis when momentum is zero). Equal-charge electrons pass; equal-charge muons and taus bounce.

### Neutrino conversions

Neutrinos invert charged-lepton signs and switch up/down or top/bottom without changing colour. Antineutrinos cycle electron → muon → tau → electron (and their corresponding antiparticles), and cycle each quark's colour red → green → blue → red. Existing pion, baryon, and W-boson conversions are otherwise unchanged outside the Higgs field.
