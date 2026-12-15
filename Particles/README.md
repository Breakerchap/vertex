# Particle scenes

Each particle type has a scene in `Particles/Types`. Open a scene in Godot and select its root node to edit its mass, speed (grid cells per tick), size, charge, flavour, colour, and antiparticle flag. The `Sprite2D` child holds its artwork. Size scales both the artwork and collision hitbox.

Emitters and reaction products instantiate these scenes through `particle_catalog.gd`, so changes to their defaults affect newly spawned particles. Speed is configured independently of mass. The family scenes and scripts provide shared behavior, including hadron constituents and gluon trails. Each quark colour has its own scene. Antiquarks are no longer supported.

## Third generation and Higgs fields

- Tau and antitau have mass 3, speed 1 and a five-grid-tick lifetime.
- Top and bottom quarks have mass 3, speed 1 and a five-grid-tick lifetime. All three colour charges are available. They pass through quarks of their own colour and cannot form pions; they can complete ordinary baryons by decaying during fusion. Different-colour quarks of opposite up/down type exchange flavour if at least one is heavy (see below). All other collisions use the ordinary mass rules: equal masses bounce; the lighter particle is consumed when masses differ, leaving the heavier particle's motion unchanged.
- The Higgs has mass 5 and speed 0.5. Its circular field is three tiles across. Moving particles inside travel at 0.5 tiles per tick (including photons, neutrinos and gluon tips); stationary, held and glass-delayed particles remain stationary. Intrinsic speed is preserved. Field membership is sampled at internal simulation-update resolution, including during motion and contact checks; overlapping fields do not stack.
- Particle-particle reactions, reflections, W forces and gluon captures are suppressed inside the field, except for direct neutrino-Higgs conversions. Captives entering a field are released. The Higgs passes through all other particles. Building interactions remain normal.
- Decay counts elapsed grid time, including while held or delayed by glass, but pauses in the Higgs field. New unstable particles start at five ticks; transmutation of an unstable particle into another unstable particle preserves its remaining lifetime. Decay creates fresh products.

| Decaying particle | Products |
|---|---|
| Tau | Muon + 2 alpha neutrinos |
| Antitau | Antimuon + 2 beta neutrinos |
| Top | Up of the same colour + positron |
| Bottom | Down of the same colour + electron |

Tau decay sends the muon forward and the two neutrinos in opposite directions exactly perpendicular to the parent heading. Both neutrinos have zero forward velocity component and travel at 1.5 tiles per tick. A stationary parent uses its last heading, or east if there is no heading. Top/bottom decay uses a two-body momentum triangle: the light quark and charged lepton travel at standard speed on separate rays, matching the parent's momentum magnitude where possible. Their directions stay at least 45° apart.

### Mass hierarchy

| Mass | Particles |
|---|---|
| 0 | Photon, alpha neutrino, beta neutrino, delta neutrino, gluon |
| 1 | Electron, positron |
| 2 | Up/down quarks, muon, antimuon |
| 3 | Pions, tau, antitau, top/bottom quarks |
| 4 | Baryons |
| 5 | W/Z and Higgs bosons |

Special particle interactions take precedence over the standard mass rules.

### Heavy quark flavour exchange

For different-colour quarks:

| | Up | Down | Top | Bottom |
|---|---|---|---|---|
| Up | π⁺ | π⁰ | Standard | Exchange |
| Down | π⁰ | π⁻ | Exchange | Standard |
| Top | Standard | Exchange | Standard | Exchange |
| Bottom | Exchange | Standard | Exchange | Standard |

For the three exchange reactions, both particles switch between up-type and down-type within their original generation: top + down → bottom + up; bottom + up → top + down; top + bottom → bottom + top. Each retains its colour, motion and remaining decay time. Products pass through each other without triggering another exchange during the same contact. Same-colour quarks pass through unchanged. The Higgs field suppresses exchange like other reactions.

### Heavy-quark baryon fusion

Three quarks with distinct red, green and blue colours may form a baryon, including any mixture of up, down, top and bottom. A top becomes an up and emits a positron; a bottom becomes a down and emits an electron. For example, top + up + down → proton + positron, and bottom + bottom + down → delta minus + 2 electrons. A heavy quark can also complete a pion of the other two colours. Three-quark fusion takes precedence over pairwise flavour exchange at a simultaneous contact; heavy-quark pairs otherwise retain their existing rules and do not form pions. The baryon keeps only light constituents and follows the existing fusion momentum rule. Emitted leptons travel at one tile per tick on distinct perpendicular rays, with a third lepton travelling backwards if needed. Balanced fusion uses the collision axis, or east if that axis is zero.

### Charged leptons

For opposite-charge charged leptons of generations a and b, annihilate the smaller stack into 2 × min(a,b) photons; retain a lepton of generation |a-b| and the heavier lepton's charge if the difference is nonzero. The survivor follows the combined incoming momentum (relative collision axis if zero), and mirrored photon pairs carry the remaining longitudinal momentum as closely as their fixed speed and minimum 20° angular spacing permit. Sideways photon momenta cancel. Balanced complete annihilation retains the original four- or six-ray burst; electron–positron products retain the existing perpendicular-ray rule.

For same-charge leptons of different generations, lower the heavier one by one generation, retain the lighter one, and emit two alpha neutrinos in opposite directions perpendicular to the combined incoming momentum (relative collision axis when momentum is zero). The two charged products use distinct axial or diagonal rays, excluding the neutrino directions. Choose the pair that best matches the incoming momentum while favouring the original lanes; all products travel at standard speeds and have at least 45° of angular separation. Neutrinos do not carry reaction momentum. Equal-charge electrons pass; equal-charge muons and taus bounce.

These are deterministic gameplay rules, not a relativistic particle model: where fixed speeds and angular separation conflict with exact momentum conservation, the game prioritises distinct trajectories and normal speeds.

### Neutrino conversions

Neutrinos have no incoming reaction momentum, and single-particle conversions retain the target trajectory (subject to the resulting particle's speed cap). An unstable product retains the target's remaining lifetime if both are unstable. Quark-to-quark conversions preserve colour.

| Family | Alpha | Beta | Delta |
|---|---|---|---|
| Charged leptons | Flip charge | Cycle electron → muon → tau → electron, preserving charge | Electron → alpha, positron → beta; positive muon/tau → up/top; negative muon/tau → down/bottom |
| Quarks | Up ↔ down; top ↔ bottom | Up ↔ top; down ↔ bottom | Up ↔ positive muon; down ↔ negative muon; top ↔ positive tau; bottom ↔ negative tau |
| Baryons | Proton ↔ neutron; Δ+ ↔ Δ− | Proton ↔ Δ+; neutron ↔ Δ− | Proton ↔ Higgs; neutron ↔ Z; Δ+ ↔ W+; Δ− ↔ W− |
| Heavy bosons | W+ ↔ W−; Z ↔ Higgs | W+ ↔ Z; W− ↔ Higgs | As in baryon row |

Lepton-to-quark conversions produce red quarks. Delta converting an electron or positron produces a single neutrino. Identical neutrinos pass through each other; any two distinct types annihilate into two perpendicular photons. Photons and neutrinos pass through one another. Neutrinos can directly convert Higgs bosons even inside the Higgs field; other reactions within the field are still suppressed.

| Pion | Alpha | Beta | Delta |
|---|---|---|---|
| π+ | π− | Two top quarks | Two positive muons |
| π0 | Neutrino reflects; pion unchanged | Top + bottom | Positive + negative muon |
| π− | π+ | Two bottom quarks | Two negative muons |

Alpha preserves constituent colours; beta preserves both colours while splitting the pion. Beta and delta products separate along distinct rays.

### Photon colour cycling

Photons are consumed when they touch a quark of any generation, cycling red → green → blue → red without altering its flavour, velocity or lifetime. Photons still split pions into their original constituent quarks.
