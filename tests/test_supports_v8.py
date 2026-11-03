"""Supports v8 and airborne v3: what the first console tests showed.

2026-10-17, Hark, after the first console tests of the drops:

- No vehicle delivery flew. GUER fields no cars, so every test was refused
  NO_VEHICLE_FIT before anything spawned; the carrier would have been GUER's
  Ghost Hawk (WEST's Huron), since the side's own carriers came before the
  Blackfish, which neither side lists. Hark: the Blackfish first (1A); try
  cars, then APCs and tanks, and let the loading decide (2B); a side with no
  troop plane flies the Blackfish's infantry variant (3A).
- "The huron lands, drops two dudes off and then goes forward into the zone":
  nobody may leave before the jump, and anything that tries is logged.
"""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MISSION = ROOT / "13715765820790864929_legacy"


def code_text(text: str) -> str:
    source = re.sub(r"/\*.*?\*/", " ", text, flags=re.S)
    return re.sub(r"//[^\n]*", " ", source)


def raw(name: str) -> str:
    return (MISSION / name).read_text(encoding="utf-8")


def function_body(source: str, name: str) -> str:
    start = source.index(f"{name} = {{")
    depth = 0
    i = source.index("{", start)
    while i < len(source):
        if source[i] == "{":
            depth += 1
        elif source[i] == "}":
            depth -= 1
            if depth == 0:
                return source[start:i + 1]
        i += 1
    raise AssertionError(f"unterminated {name}")


CORE = code_text(raw("ITW_CLASH_Supports.sqf"))
AIRBORNE = code_text(raw("ITW_CLASH_SupportsAirborne.sqf"))


def test_versions():
    assert "ITW_CLASH_SupportsVersion = 16;" in raw("ITW_CLASH_Supports.sqf")
    assert "ITW_CLASH_SupportsAirborneVersion = 8;" in raw("ITW_CLASH_SupportsAirborne.sqf")


# ------------------------------------------------------------ 1A the carrier


def test_each_side_flies_its_own_carrier_never_a_fallback():
    # Hark, 2026-11-01: the Blackfish was a testing variable.
    pick = function_body(CORE, "ITW_CLASH_Supports_fnc_PickClass")
    viv = pick[pick.index('case "VIV": {'):pick.index('case "HELI";')]
    assert "_preferred" not in viv
    assert '["","NO_AIRCRAFT"]' in viv


def test_a_carrier_that_loads_nothing_is_not_spawned_again():
    run = function_body(AIRBORNE, "ITW_CLASH_SupportsAirborne_fnc_RunVehicle")
    assert "ITW_CLASH_SupportsUnfitCarriers pushBackUnique _class;" in run
    assert run.index('"vehicle-unfit"') < run.index("ITW_CLASH_SupportsUnfitCarriers pushBackUnique _class;")
    assert 'ITW_CLASH_SupportsUnfitCarriers = [];' in raw("ITW_CLASH_Supports.sqf")


def test_model_carrier_order():
    def pick(side_carriers, unfit, loads, planes):
        usable = [c for c in side_carriers if c not in unfit]
        key = lambda c: loads[c] + (1000000 if c in planes else 0)
        return max(usable, key=key) if usable else ""
    loads = {"osprey": 200000, "hercules": 28000, "chinook": 9000}
    planes = ["hercules"]
    assert pick(["hercules", "osprey", "chinook"], [], loads, planes) == "hercules"
    assert pick(["hercules", "osprey", "chinook"], ["hercules"], loads, planes) == "osprey"
    assert pick(["osprey"], ["osprey"], loads, planes) == ""
    assert pick([], [], loads, planes) == ""


def test_a_transport_plane_drops_a_vehicle_it_never_carried():
    # Hark, 2026-11-01, after Antistasi: the vehicle appears at the release.
    run = function_body(AIRBORNE, "ITW_CLASH_SupportsAirborne_fnc_RunVehicle")
    assert "private _airdrop = [_class] call ITW_CLASH_Supports_fnc_IsAirdropPlane;" in run
    assert "[_side,_airdrop] call ITW_CLASH_Supports_fnc_DeliveryVehicles" in run
    assert run.index('case "RELEASE": {') < run.index("ITW_CLASH_SupportsAirborne_fnc_AirdropVehicle")
    assert "if (!_airdrop && {!alive _car}) exitWith" in run
    drop = function_body(AIRBORNE, "ITW_CLASH_SupportsAirborne_fnc_AirdropVehicle")
    assert "(getMass _candidate) <= _load" in drop
    assert "_car allowCrewInImmobile true;" in drop
    assert "ITW_CLASH_SupportsVehicleAirdropOffset" in drop
    assert "_car setVelocity [(_velocity#0) * 0.2,(_velocity#1) * 0.2,-1];" in drop
    plane = function_body(CORE, "ITW_CLASH_Supports_fnc_IsAirdropPlane")
    assert '"vtol") == 0' in plane
    pick = function_body(CORE, "ITW_CLASH_Supports_fnc_PickClass")
    viv = pick[pick.index('case "VIV": {'):pick.index('case "HELI";')]
    assert "ITW_CLASH_Supports_fnc_IsAirdropPlane" in viv


# ------------------------------------------------- 2B what can be delivered


def test_delivery_is_ifvs_only():
    """Hark, 2026-11-03: "upgrade the drops to only drop IFV's". An autocannon
    and a squad's seats; the factions' own IFV tag files the BMDs as airborne
    and the M1134 TOW carrier as an IFV, so it is not read."""
    vehicles = function_body(CORE, "ITW_CLASH_Supports_fnc_DeliveryVehicles")
    assert "[_class] call ITW_CLASH_Supports_fnc_IsIFV" in vehicles
    assert vehicles.index("ITW_CLASH_Supports_fnc_IsFightingAPC") < vehicles.index("ITW_CLASH_Supports_fnc_IsIFV")
    ifv = function_body(CORE, "ITW_CLASH_Supports_fnc_IsIFV")
    assert "_tankGun || {_cannon && {([_class] call ITW_CLASH_Supports_fnc_CargoSeats) >= ITW_CLASH_SupportsIFVMinSeats}}" in ifv
    # Hark: "keep the sprut". A tank gun needs no seats.
    assert '_role getOrDefault ["tankGun",false]' in ifv and '_role getOrDefault ["cannon",false]' in ifv
    # The BMP gunner sits in a person turret; only cargo seats are skipped.
    assert '(getText (_x >> "proxyType")) isNotEqualTo "CPCargo"' in ifv
    assert "isPersonTurret" not in ifv and "ConfigMagazines" not in ifv
    assert '"_ifv" in' not in ifv and "editorSubcategory" not in ifv
    assert '"ITW_CLASH_SupportsIFVMinSeats",4' in CORE

def test_delivery_is_fighting_apcs_and_ifvs_only():
    # Hark, 2026-11-01: no cars, no tanks, no AMPV medical.
    vehicles = function_body(CORE, "ITW_CLASH_Supports_fnc_DeliveryVehicles")
    assert 'missionNamespace getVariable [_prefix + "Apc" + _x,[]]' in vehicles
    assert '} forEach ["ClassesAttack","ClassesDual"];' in vehicles
    assert '"Car"' not in vehicles and '"Tank"' not in vehicles
    assert "!(_class in _airDefence)" in vehicles
    assert "[_class] call ITW_CLASH_Supports_fnc_IsFightingAPC" in vehicles
    assert '_anyVehicle || {getNumber (configFile >> "CfgVehicles" >> _class >> "VehicleTransport" >> "Cargo" >> "canBeTransported") == 1}' in vehicles
    fighting = function_body(CORE, "ITW_CLASH_Supports_fnc_IsFightingAPC")
    for needle in ['"apc" in _category', '"ifv" in _category', '"attendant"', '"engineer"', '"artilleryScanner"', '"transportRepair"']:
        assert needle in fighting, needle
    classes = function_body(CORE, "ITW_CLASH_Supports_fnc_Classes")
    assert 'if (_kind isEqualTo "DELIVERY") exitWith {' in classes
    assert "[_side,_planes isNotEqualTo []] call ITW_CLASH_Supports_fnc_DeliveryVehicles" in classes


def test_the_run_gives_every_vehicle_the_same_chance():
    run = function_body(AIRBORNE, "ITW_CLASH_SupportsAirborne_fnc_RunVehicle")
    assert "private _cars = ([_side,_airdrop] call ITW_CLASH_Supports_fnc_DeliveryVehicles) call BIS_fnc_arrayShuffle;" in run
    assert "DeliveryTiers" not in run
    load = function_body(AIRBORNE, "ITW_CLASH_SupportsAirborne_fnc_LoadVehicle")
    assert "} forEach _cars;" in load
    assert "BIS_fnc_arrayShuffle" not in load


def test_a_side_with_nothing_to_carry_is_never_offered_a_delivery():
    gate = function_body(CORE, "ITW_CLASH_Supports_fnc_FlavorGate")
    assert 'case ((_row getOrDefault ["aircraft",""]) isEqualTo "VIV" && {([_side,"DELIVERY"] call ITW_CLASH_Supports_fnc_Classes) isEqualTo []}): {"NO_VEHICLE_FIT"};' in gate
    # Refused before the money is read, so it never reads as "saving up".
    assert gate.index('{"NO_VEHICLE_FIT"}') < gate.index('{"INSUFFICIENT_FUNDS"}')
    direct = function_body(CORE, "ITW_CLASH_Supports_fnc_DirectPick")
    assert 'if (([_side,"DELIVERY"] call ITW_CLASH_Supports_fnc_Classes) isEqualTo []) then {_failed = "NO_VEHICLE_FIT"};' in direct


# ------------------------------------------------------- 3A the troop plane


def test_a_side_without_a_troop_plane_does_not_fly_the_drop():
    source = raw("ITW_CLASH_Supports.sqf")
    assert "ITW_CLASH_SupportsPlaneTroopClasses" not in source
    pick = function_body(CORE, "ITW_CLASH_Supports_fnc_PickClass")
    plane = pick[pick.index('case "HELI";'):]
    assert 'if (_carriers isEqualTo []) exitWith {["","NO_AIRCRAFT"]};' in plane
    assert "planeTroop=%46" in source


# --------------------------------------------- "the huron lands" (airborne v3)


def test_the_squads_ride_without_a_will_of_their_own():
    hold = function_body(AIRBORNE, "ITW_CLASH_SupportsAirborne_fnc_HoldCargo")
    assert "_veh setUnloadInCombat [false,false]" in hold
    assert '_x disableAI "AUTOCOMBAT"' in hold and '_x enableAI "AUTOCOMBAT"' in hold
    assert '_group setBehaviourStrong "CARELESS"' in hold and '_group setBehaviour "AWARE"' in hold
    run = function_body(AIRBORNE, "ITW_CLASH_SupportsAirborne_fnc_Run")
    held = run.index("[_veh,_squads,true] call ITW_CLASH_SupportsAirborne_fnc_HoldCargo;")
    assert run.index('["boarded",[') < held < run.index("while {_result isEqualTo []} do {")
    jump = run.index("[_veh,grpNull,_squads,[]] call ITW_AtkUnloadAirplane;")
    released = run.index("[_veh,_squads,false] call ITW_CLASH_SupportsAirborne_fnc_HoldCargo;")
    assert jump < released
    lost = run[run.index('case "LOST": {'):]
    assert "[_veh,_squads,false] call ITW_CLASH_SupportsAirborne_fnc_HoldCargo;" in lost


def test_a_passenger_who_is_told_to_get_out_is_put_back_and_said():
    keep = function_body(AIRBORNE, "ITW_CLASH_SupportsAirborne_fnc_KeepAboard")
    assert "if ((assignedVehicle _unit) isNotEqualTo _veh) then {" in keep
    assert "_unit assignAsCargo _veh;" in keep and "[_unit] orderGetIn true;" in keep
    for event in ['"passenger-reassigned"', '"passenger-out-early"', '"touched-down"']:
        assert event in keep, event
    # Each said once.
    assert "if !(_unit in _reassigned) then {" in keep
    assert "if !(_unit in _early) then {" in keep
    assert "if (!_touched && {isTouchingGround _veh || {((getPos _veh)#2) < 3}}) then {" in keep
    run = function_body(AIRBORNE, "ITW_CLASH_SupportsAirborne_fnc_Run")
    loop = run[run.index("while {_result isEqualTo []} do {"):run.index('switch (_result#0) do {')]
    assert "[_support,_veh,_aboard,_dz,_keep] call ITW_CLASH_SupportsAirborne_fnc_KeepAboard;" in loop
    # The release line carries the count of each.
    assert "count (_keep#1),count (_keep#0),_keep#2" in run


def test_boarding_never_overfills():
    # Hark asked whether the Huron was packed too full: a man without a seat
    # is deleted at the base, and a squad under strength stays home.
    board = function_body(AIRBORNE, "ITW_CLASH_SupportsAirborne_fnc_Board")
    assert "_x moveInCargo _veh;" in board
    assert "deleteVehicle _x;" in board
    assert "< ITW_CLASH_SupportsAirborneMinSquad) then {" in board


# ------------------------------------- console strike tests, both sides (v8)

DEBUG = code_text(raw("ITW_CLASH_SupportsDebug.sqf"))


def test_debug_version_and_commands():
    source = raw("ITW_CLASH_SupportsDebug.sqf")
    assert "ITW_CLASH_SupportsDebugVersion = 2;" in source
    assert "commands=Drop,Strike,BiteBack,Status,Fill sides=one-or-BOTH" in source


def test_a_test_strike_is_the_commanders_own_pick_near_the_point():
    # Hark 1A: the pool's own clustering and scoring, centred on the point.
    strike = function_body(DEBUG, "ITW_CLASH_SupportsDebug_fnc_Strike")
    assert '_context set ["test",true];' in strike
    # The point rides on the context: a target's fourth slot is the
    # assessment's picture entry (2026-10-18, see test_strike_hotfix.py).
    assert '_context set ["at",_point];' in strike
    assert "[_context,[[_objective,_reason,1]],[_flavor]] call ITW_CLASH_Supports_fnc_StrikeCandidates;" in strike
    assert '([_candidates,[],{_x get "weight"},"DESCEND"] call BIS_fnc_sortBy)#0' in strike
    for needle in ['_pick set ["wallet","TEST"];', '_pick set ["price",0];', '_pick set ["test",true];',
                   "[_context,_pick] call ITW_CLASH_Supports_fnc_Admit"]:
        assert needle in strike, needle
    assert '"test-launched"' in strike and '"test-refused"' in strike
    # A refusal says what the pool refused it on.
    assert '_x params ["_excluded","","","_why"];' in strike


def test_the_strike_pool_takes_a_point_and_flavors_and_a_test_skips_only_the_economy():
    body = function_body(CORE, "ITW_CLASH_Supports_fnc_StrikeCandidates")
    assert 'params ["_context","_targets",["_flavors",ITW_CLASH_SupportsStrikeFlavors]];' in body
    assert '_x params ["_index","_reason","_urgency"];' in body
    assert 'private _at = if (_test) then {_context getOrDefault ["at",[]]} else {[]};' in body
    assert "} forEach _flavors;" in body
    assert "if (!_test) then {[_context,_clusters] call ITW_CLASH_Supports_fnc_CountCrossings};" in body
    assert 'if (!_test && {(_ledger get "cash") < ([_flavor,_reason] call ITW_CLASH_Supports_fnc_Price)}) then {' in body
    assert 'if (!_test && {(_route#0) isEqualTo "AIR_DENIED"}) then {' in body
    # Hark 2A: danger close is asked of a test exactly as of a real strike.
    assert '[_context,_flavor,-1,_targetKey,"DANGER_CLOSE"] call ITW_CLASH_Supports_fnc_Exclude;' in body
    assert "_test" not in body[body.index('"DANGER_CLOSE"') - 400:body.index('"DANGER_CLOSE"')]
    gate = function_body(CORE, "ITW_CLASH_Supports_fnc_FlavorGate")
    for reason in ["LANE_BUSY", "RELAUNCH", "COOLDOWN", "INSUFFICIENT_FUNDS"]:
        line = [l for l in gate.splitlines() if '{"%s"}' % reason in l][0]
        assert "!_test" in line, reason
    disabled = [l for l in gate.splitlines() if '{"DISABLED"}' in l][0]
    assert "_test" not in disabled
    # The pre-run asks danger close of every strike, test or not.
    prerun = function_body(CORE, "ITW_CLASH_Supports_fnc_PreRun")
    strike = prerun[prerun.index('if (_routine isEqualTo "STRIKE") then {'):prerun.index('if (_routine isEqualTo "DROP"')]
    assert "_test" not in strike and '"DANGER_CLOSE"' in strike


def test_every_test_runs_for_both_sides_on_request():
    # Hark: "we should build supports debugs for both faction though for
    # parity reasons."
    both = function_body(DEBUG, "ITW_CLASH_SupportsDebug_fnc_IsBoth")
    assert '(toUpperANSI _side) isEqualTo "BOTH"' in both
    for name, call in [
        ("ITW_CLASH_SupportsDebug_fnc_Drop", "[_flavor,_where,_x,_reason] call ITW_CLASH_SupportsDebug_fnc_Drop"),
        ("ITW_CLASH_SupportsDebug_fnc_Strike", "[_flavor,_where,_x] call ITW_CLASH_SupportsDebug_fnc_Strike"),
        ("ITW_CLASH_SupportsDebug_fnc_BiteBack", "[_where,_x] call ITW_CLASH_SupportsDebug_fnc_BiteBack"),
        ("ITW_CLASH_SupportsDebug_fnc_Fill", "[_x,_wallet] call ITW_CLASH_SupportsDebug_fnc_Fill"),
    ]:
        body = function_body(DEBUG, name)
        assert "if ([_side] call ITW_CLASH_SupportsDebug_fnc_IsBoth) exitWith {" in body, name
        assert "(call ITW_CLASH_SupportsDebug_fnc_BothSides) apply {" + call + "}" in body, name
    status = function_body(DEBUG, "ITW_CLASH_SupportsDebug_fnc_Status")
    assert "call ITW_CLASH_SupportsDebug_fnc_BothSides" in status
