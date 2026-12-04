# Prosecute: how a C.L.A.S.H. vehicle attacks

Design, 2026-12-04. Nothing here is built. It replaces HAL's armour attack for
AI vehicle groups with a find, engage, destroy loop, and it is meant to be
settled on paper and in an engine test before any code is written.

Hark: "we want a essentially 'visualize, engage, destroy' waypoint. Find the
target, get in range, kill, versus 'hail mary close to the target, then get
close to attack'."

## 1. The problem

AI vehicles drive into the line and die. In the 2026-11-02 game (4 hours),
Russian vehicle groups lived a median of 15 minutes. Of 182 that died, the last
order before death was a MOVE for 74, a SAD for 62 and a SENTRY for 26, and 43
died with that order within 400 m of an objective centre.

### What HAL does

`HAL_GoAttArmor` (`NR6 Hal/.../HAL/GoAttArmor.sqf`, dispatched as pattern `ARM`
from `HAC_fnc.sqf:1036`), called with `[_unitG, _Trg, _HQ, _request]`:

1. Clears the group's waypoints, marks it Busy and counts itself on the target
   (`ArmorAttacked`).
2. Adds a **MOVE** to a point about 500 m from the target, out to the side
   (`500 * RydHQ_AttArmDistance`, offset sideways from the HQ-to-target line;
   the first attacker flanks one way, the second the other, the third and later
   come straight in and stop about 500 m short).
3. Waits for the group to arrive (`RYD_Wait`, up to about 24 s stopped).
4. Adds a **SAD** at the midpoint between that point and where the target is
   now, about 250 m from it.
5. Every waypoint is written in combat mode **RED**.
6. On the way out it returns the group to `RydHQ_AttackAv`, clears Busy and
   decrements `ArmorAttacked`.

### What the engine does with that

From the BIKI, as Hark pasted it:

- **SAD** "only makes the AI search the vicinity of the waypoint itself, not
  affect their behavior on their way". How far it searches depends on the
  leader's expected travel time: about 50 m on foot, up to 300 m for a
  helicopter. A vehicle searches far more than a soldier, so a SAD 250 m from
  the target is a sweep that takes in the target.
- **RED** is "fire at will, engage at will/loose formation". "Engage at will
  means AI can form subgroups and break off to engage known or assigned
  enemies." A vehicle crew is usually its own group, so in RED the vehicle
  leaves its orders to chase any enemy it knows about.
- **YELLOW** is "fire at will, keep formation": it shoots what it sees and
  stays on its orders.
- **GREEN** holds fire, but shoots back when fired on, when enemies get too
  close, or at a target its leader assigns.
- Setting **BLUE** "clears the attack target commands from AI subgroups" and
  does not touch `assignedTargets`.
- Combat mode changes only by script or by waypoint: a waypoint going active
  applies its own mode.

What groups know about is not small. HAL's `HAL_Rev` reveals each known enemy
to every group within `RydxHQ_NEAware` every 20 s, and
`ITW_CLASH_ContactRelay.sqf` does the same at HAL's level out to 1,500 m. In
RED, everything a vehicle has heard about is something it may go and hunt.

### What we do not know

Nothing in the logs records where a vehicle was when it died, what killed it,
or from how far. The deaths fit five explanations equally well: RED hunting,
the 500 m and 250 m waypoint placement, HAL's capture orders driving into
towns, the route to the approach point passing the enemy, or plain attrition of
cheap vehicles. Prosecute addresses the first two and the route. Section 8
adds a death log that separates all five.

## 2. What Prosecute does

A vehicle sent at a target finds a position it can shoot from, stops, and
fights from there. It moves when it has been noticed, sideways or back and
never forward, and it keeps fighting until the target is dead, lost, or the
vehicle is losing.

Three rules:

- **No gun tables.** The engine already decides when a gun can reach a target
  (each weapon's AI fire modes: about 3,500 m for a T-72's 125 mm, 3,000 m for
  30 mm autocannon, 1,100 m for Kord and PKT, 5,500 m for Kornet, 3,750 m for
  TOW). The vehicle's own first shot stands in for its range.
- **HAL still decides who attacks what.** HAL picks the target, the attacker
  and the flank. Prosecute replaces only how the vehicle fights it.
- **The engine picks each shot.** The tasked target is revealed, never locked
  on. The gunner engages whatever it judges most dangerous, which is how a tank
  deals with the AT team between it and the tank it was sent for.

## 3. States

| State | The vehicle | Leaves when |
|---|---|---|
| **Approach** | drives toward the target's last known position, YELLOW | a stop trigger (below) fires: **Engage**; reaches the cap: **Wait** |
| **Engage** | stopped, shooting; the engine picks each shot | tasked target dead: **Done**; a relocate trigger: **Relocate**; nothing in sight for 15 s: back to **Approach** if the tasked target is still known and was not seen, else **Wait** |
| **Relocate** | moves 100-200 m sideways or back, same range from the threat | stops: **Engage** if it can see a threat, else **Wait** |
| **Wait** | holds and watches the tasked target's last known position | closing: keep holding; opening or still after a while: **Reacquire**; stale: **Reset** |
| **Reacquire** | advances toward the last known position, a step at a time | sees it or fires: **Engage**; reaches its range floor: **Wait** |
| **Reset** | ends the job and hands the group back to HAL | always |

**Done** is a Reset with the target dead.

### Stop triggers (Approach and Reacquire)

In order of what usually happens first:

1. **Line of sight.** CLASH's own check, from the gunner's eye to the target's
   last known position (`checkVisibility` against terrain and objects). The
   moment it is clear, stop and reveal the target to the crew, so the gunner
   knows where to look. This does not wait for the AI to notice the target,
   which can be hundreds of metres later.
2. **A real shot.** Any shot at any enemy (see 5.2 for what counts). A tank
   does not drive past infantry to reach a tank, "especially when that infantry
   can have launchers" (Hark). It fights what it meets from range, then goes
   on.
3. **The cap.** Reaching a set distance short of the last known position
   without either of the above. Then Wait. This only trips where line of sight
   never comes: towns, ridges, night, fog, or a target that has moved on.

### Relocate triggers (Engage and Wait only)

1. **Hit.** Any damage while stopped.
2. **Missile incoming.** The `IncomingMissile` event, the earliest warning there
   is. Pop smoke and move at once; go back as well as sideways.
3. **Too long in one spot.** About 30-45 s of firing from one position. Longer
   when nothing is shooting back, so a good hull-down spot is not given up for
   no reason.
4. **Infantry too close.** Enemy infantry within about 200 m: move back,
   opening the range instead of waiting for the AT round.

Not while moving, not merely because the target went out of sight (that is
Wait), and not within about 20 s of the last relocation. After 3-4
relocations in one job the vehicle is losing the exchange: Reset.

### Where Relocate goes

Sideways along the same range from the threat, alternating sides, 100-200 m.
Back as well after a heavy hit or a missile. Never forward. A spot must be
passable (no water, cliff, dense forest or town), clear of friendly units, and
should keep line of sight to the last known threat position. If neither side
works, go back; if back does not work, stay.

### Wait

Reads where the target is going from the crew's own knowledge
(`targetKnowledge`: last seen position and time), smoothed over a few readings
because the position is an estimate:

- **Closing:** hold. It is driving into the guns.
- **Opening:** Reacquire.
- **Not moving or not updated, out of sight:** hold for a while, then try one
  Reacquire. It may only be behind a ridge.
- **Stale** (no one of ours has seen it for about 2 minutes): Reset.

### Reacquire and the range floor

The distance of the vehicle's first shot at a threat is its proven range for
this job. Reacquire only ever closes back to that range, along the line to the
last known position, a few hundred metres per step. Two guards:

- **A floor.** A first shot at 100 m from an ambush must not become the
  vehicle's range, or Reacquire would later walk it back to 100 m. The floor is
  a fixed minimum by vehicle kind (5.5).
- **A step closer when it achieves nothing.** A first shot at 3 km with poor
  odds would otherwise plink forever. If it has fired at the tasked target for
  a while with no effect, allow one step closer and lower the remembered range.

## 4. Combat modes

- **Taking over:** BLUE, then YELLOW. BLUE cancels any RED chase the group is
  already on; `assignedTargets` survives, so the revealed target stays known.
- **Throughout:** YELLOW. GREEN on the approach (quiet until in position) is a
  variant for the engine test, not the default: it removes the "a real shot"
  stop trigger and brings back focus on an assigned target.
- **Prosecute owns the group's waypoints.** HAL writes RED into every waypoint
  it creates, and a waypoint going active applies its mode. Prosecute's own
  waypoints are YELLOW, and HAL must not add any while the job runs (5.1).
- **On Reset:** the group goes back to HAL in YELLOW. Whether vehicles should
  stay YELLOW between jobs is worth testing as a rule of its own.

## 5. Edge cases and their answers

### 5.1 HAL waits on the waypoints

`HAL_GoAttArmor` sits in `RYD_Wait` until the group has no waypoints, then adds
its SAD. Steering the vehicle with `doMove` alone looks to HAL like an arrival,
and the SAD comes back.

**Answer:** Prosecute replaces `HAL_GoAttArmor` for eligible groups, the way
`ITW_CLASH_ServiceExecutionGuards.sqf` already wraps it
(`ITW_CLASH_ServiceExecution_fnc_GoAttArmorBase`). The wrapper does HAL's own
bookkeeping at both ends: on entry it clears waypoints, sets Busy and counts
itself on the target's `ArmorAttacked`; on exit it returns the group to
`RydHQ_AttackAv`, clears Busy and runs `RYD_VarReductor` on the target, exactly
as the native script does. Groups that are not eligible go to the native
script unchanged.

### 5.2 What counts as a shot

The `Fired` event also fires for smoke launchers and countermeasures. Count
only shots at an enemy: not smoke, flares or chaff. A coax burst at a lone
rifleman still counts, because the gunner judged it worth shooting; the 15 s
resume rule keeps such stops short.

### 5.3 A vehicle that never fires or sees

Covered by the approach cap and Wait. Without the cap, every case where line of
sight never comes ends on the last known position, which is the hail-mary.

### 5.4 Every exit undoes everything

Whatever holds the vehicle in place (stop orders, `forceSpeed`, any disabled AI
feature) and every event handler Prosecute adds must be removed on every exit:
target dead, crew dead, vehicle destroyed, group deleted, HAL or COLOSSUS taking
the group back, mission end. One missed exit leaves a tank frozen for the rest
of the game. One cleanup function, called from all of them.

### 5.5 Which groups are eligible

To start with:

- AI-led. Never a group with a player in it, nor a vehicle with a player gunner.
- One land vehicle in the group, and the group's leader in a crew seat.
- Not reserved by another C.L.A.S.H. owner (`ITW_CLASH_DualHAL_fnc_IsLifecycleReserved`).

Left to the native script for now:

- **Groups with several vehicles.** A platoon is one group, and the others
  follow the leader's moves. Driving it as one unit or splitting it is a later
  decision.
- **IFVs carrying their own infantry.** The passengers dismount on contact, and
  a leader in the back makes the vehicle follow a man on foot.

### 5.6 Noisy knowledge

`targetKnowledge` gives an estimate whose error grows the longer the target goes
unseen, and the position does not update at all while unseen. Closing and
opening are judged over several readings with a dead band; "not updated" is
treated as "not moving".

### 5.7 Immobilised, or out of main-gun ammunition

Immobilised: engage from where it is, no relocation. Main gun empty: it cannot
hurt what it was sent for, so Reset and let resupply have it.

### 5.8 What counts as done

- A vehicle target: destroyed, or crew dead or out.
- An infantry target: the group broken (few left alive, or fleeing), not every
  man dead.
- A target inside a town rarely gives line of sight; it goes stale and Resets,
  which is acceptable.

### 5.9 Other owners

Resupply claiming the group, GTFO withdrawing it, the service lifecycle banking
it, crew remnant cleanup, and COLOSSUS orders must all see that Prosecute holds
the group, through the existing lifecycle reservation. Prosecute in turn yields
at once (Reset) to a withdrawal or a COLOSSUS order.

### 5.10 Not covered by Prosecute

- **Capture orders** (`HAL_GoCapture`) drive vehicles to the objective centre.
  They need the same idea: stop at the edge and support the infantry. A
  separate step (section 9).
- **Vehicles on infantry or flank attacks** (`HAL_GoAttInf`, `HAL_GoFlank`).
- **Matching.** Prosecute keeps a car alive while it fights a tank it cannot
  hurt. Which vehicle HAL sends at which target is the taxonomy's job, under the
  AT-role ruling (HArmor is tank guns only; IFVs defend but never hunt tanks).

### 5.11 More than one hunter on a target

HAL may send two vehicles at the same target. Each prosecutes on its own, which
is fine; HAL's `ArmorAttacked` count still limits how many it sends, as long as
the wrapper keeps that count (5.1).

### 5.12 Cost

Dozens of vehicles may prosecute at once. One shared loop over all jobs, not a
loop per vehicle, and no per-frame work. Line-of-sight checks only in Approach
and Reacquire, a few per second at most.

## 6. Starting numbers

All are guesses for the engine test to tune.

| Setting | Start | What it does |
|---|---|---|
| Approach cap | 600 m short of the last known position (300 m for cars) | where a blind approach stops and Waits |
| Detour resume | 15 s with nothing in sight | back to Approach after a fight on the way |
| Stand-too-long | 40 s firing from one spot; 90 s if nothing shoots back | relocate trigger 3 |
| Infantry too close | 200 m | relocate trigger 4 |
| Relocate step | 100-200 m | sideways, or back |
| Relocate cooldown | 20 s | no bouncing |
| Relocations per job | 4 | then Reset |
| Wait before trying Reacquire | 45 s | when the target is out of sight and not moving |
| Stale | 120 s since anyone of ours saw it | then Reset |
| Reacquire step | 250 m | per advance |
| Range floor | 400 m armour, 250 m cars | Reacquire never closes past this |
| No-effect step closer | 60 s firing at the target with no damage | allow one Reacquire step inside the remembered range |
| Job timeout | 10 min | then Reset |

## 7. Engine A/B test

Headless `arma3server_x64.exe` with the user's mod list (the recipe in the
`arma-headless-probe` notes), on Altis for real terrain.

**Setups**, each run with HAL's pattern (MOVE then SAD in RED) and with
Prosecute, same start positions, several runs each:

1. An IFV (BMP-2, M2A3) against a tank (T-72, M1A2) at 1,500 m.
2. A tank against an infantry squad with launchers, in a treeline at 800 m.
3. An armed car (Tigr, M1151) against an infantry squad at 700 m.
4. A tank against a tank, with an AT team between them at 600 m from the
   attacker.

**Measured:** target destroyed (and how long it took), attacker lost, closest
approach to the target, distance at first shot, shots fired, relocations, and
whether each Prosecute state fired as designed.

**Also answered:**

- Does a lone vehicle in YELLOW hold its position under fire, or reposition on
  its own?
- Does it engage a target it only knows about from a reveal?
- Does it re-acquire the target after a relocation?
- Does the step-closer rule ever trip, and is it needed?
- Does the GREEN-approach variant do better?

## 8. Logging

Every line tagged `prosecute-` through the shared C.L.A.S.H. logger:

- `prosecute-start` group, vehicle, target, distance, flank.
- `prosecute-state` every transition, with the reason and the distance to the
  target.
- `prosecute-relocate` the trigger, the step taken, and the spot it chose.
- `prosecute-end` the outcome (done, lost, stale, damaged, timeout, yielded),
  shots, relocations, time.

And, independent of Prosecute, a **vehicle death log**: one line per destroyed
AI vehicle with its class and side, the killer's class and distance, its
current waypoint type and its distance from that waypoint, its combat mode,
which order it was on and for how long, and its distance from the front. This
is what separates the five explanations in section 1 and measures Prosecute
against the native attack in the same game.

Built 2026-12-04 in `ITW_CLASH_CombatDiagnostics.sqf` v5, observation only:
`CLASH DIAG | vehicle-death | [...]`, field order in the file's v5 note. HAL's
orders are not named in the log; the line carries the flags that tell them
apart (Busy, capturing, defending, withdrawing, HAL's attack target), and how
long the group had been on its order comes from the `group-state` lines before
it. `ITW_CLASH_CombatDiagnosticsVehicleDeaths = false` turns it off.

## 9. Order of work

1. **The vehicle death log.** Built (CombatDiagnostics v5). Observation only; one game on the current build
   shows how much of the problem each explanation accounts for.
2. **The engine A/B test** (section 7), with a stand-alone Prosecute loop.
3. **Build Prosecute** into C.L.A.S.H. as one owner file,
   `ITW_CLASH_Prosecute.sqf`, wrapping `HAL_GoAttArmor` for eligible groups.
4. **Capture orders** for vehicles: stop at the objective's edge and support,
   if the death log shows they matter.
5. **Platoons and IFVs with cargo**, if the single-vehicle version proves out.

## 10. Open questions

- What combat mode HAL gets a vehicle back in after Reset, and whether vehicles
  should stay YELLOW between jobs.
- Whether multi-vehicle groups move as one unit or are prosecuted vehicle by
  vehicle.
- Whether an IFV should drop its infantry before Prosecute takes it.
- Whether the step-closer rule is needed at all, or the AI's long shots kill
  well enough.
- Whether the contact relay's 1,500 m should be shorter for vehicle groups once
  they are no longer in RED.
