"""The LAFS bridge: CLASH decides, LAFS flies the attack run.

Hark, 2026-11-03: "next, we wire up LAFS to cas and strike calls." HAL's
plane CAS is one search-and-destroy waypoint, and the 2026-11-02 game's
Su-25s lived 1.5 to 10 minutes orbiting low over it. LAFS (a mod, APL-ND,
called and never copied) flies scripted runs; the private LAFS_Fixes patch
makes them follow the vehicle and end.
"""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MISSION = ROOT / "13715765820790864929_legacy"
ADDON = ROOT / "CLASH HAL Additions" / "addons" / "clash_hal_additions"


def text(path: Path) -> str:
    return path.read_bytes().decode("utf-8").replace("\r", "")


def code_only(source: str) -> str:
    source = re.sub(r"/\*.*?\*/", " ", source, flags=re.S)
    return re.sub(r"//[^\n]*", " ", source)


def function_body(source: str, name: str) -> str:
    start = source.index(f"{name} = {{")
    depth = 0
    i = source.index("{", start)
    while True:
        if source[i] == "{":
            depth += 1
        elif source[i] == "}":
            depth -= 1
            if depth == 0:
                return source[start:i + 1]
        i += 1


BRIDGE = code_only(text(MISSION / "ITW_CLASH_LAFSBridge.sqf"))
STRIKE = code_only(text(MISSION / "ITW_CLASH_SupportsStrike.sqf"))
GOATTAIR = code_only(text(ADDON / "hal" / "GoAttAir.sqf"))


def test_it_runs_only_with_lafs_and_its_fixes_loaded():
    assert 'private _lafs = !isNil "LAFS_fnc_planeBombMission";' in BRIDGE
    assert 'private _fixes = isClass (configFile >> "CfgPatches" >> "LAFS_Fixes_Private");' in BRIDGE
    assert "ITW_CLASH_LAFSBridgeReady = _lafs && {_fixes};" in BRIDGE
    ready = function_body(BRIDGE, "ITW_CLASH_LAFS_fnc_Ready")
    assert "ITW_CLASH_LAFSEnabled && {ITW_CLASH_LAFSBridgeReady}" in ready
    assert "ITW_CLASH_LAFSBridgeVersion = 1;" in BRIDGE


def test_no_lafs_code_is_copied():
    """APL-ND: call the mod, never carry its code."""
    for needle in ["fnc_unstuckPlane", "LAFS_fnc_spotterCycle", "LAFS_fnc_groupScan", "forceWeaponFire"]:
        assert needle not in BRIDGE, needle


def test_a_run_is_handed_back_and_flies_no_airfield_logic():
    fly = function_body(BRIDGE, "ITW_CLASH_LAFS_fnc_Fly")
    assert '_group setVariable ["LAFS_var_noAirfield",true,true];' in fly
    assert '_group setVariable ["LAFS_var_freeForCASMission",false,true];' in fly
    # _repeatMission true: LAFS ends by freeing the group instead of landing it.
    assert "[_group,_kind,_mission],[_target,0,0,0,1,0],100,0,_enemies,_side,[_side],true" in fly
    assert "] spawn _function;" in fly
    assert "if (!scriptDone _handle) then {terminate _handle};" in fly
    assert "time > _deadline" in fly and "ITW_CLASH_LAFSPassTimeout" in fly


def test_the_run_is_picked_from_what_is_loaded():
    mission = function_body(BRIDGE, "ITW_CLASH_LAFS_fnc_Mission")
    plane = mission[mission.index('if (_veh isKindOf "Plane") then {'):]
    assert plane.index('"PlaneBomb"') < plane.index('"PlaneRockets"') < plane.index('"PlaneGun"')
    # A helicopter's gunner keeps C.L.A.S.H.'s sortie for guided missiles.
    heli = mission[mission.index('_veh isKindOf "Helicopter"'):]
    assert '{_has get "rockets"}' in heli and '{!(_has get "guidedAT")}' in heli
    loadout = function_body(BRIDGE, "ITW_CLASH_LAFS_fnc_Loadout")
    assert "(_veh ammo _weapon) <= 0" in loadout
    for needle in ['"BombCore"', '"RocketPods"', '"CannonCore"', '"missiles_DAR"', '"weapon_LGBLauncherBase"']:
        assert needle in loadout, needle


def test_nothing_is_flown_inside_our_own_peoples_line():
    """LAFS never checks for friendlies, so the bridge does, every time."""
    danger = function_body(BRIDGE, "ITW_CLASH_LAFS_fnc_DangerClose")
    assert "ITW_CLASH_Supports_fnc_DangerClose" in danger
    pick = function_body(BRIDGE, "ITW_CLASH_LAFS_fnc_PickTarget")
    assert "call ITW_CLASH_LAFS_fnc_DangerClose" in pick
    strike = function_body(BRIDGE, "ITW_CLASH_LAFS_fnc_StrikePass")
    assert strike.index("ITW_CLASH_LAFS_fnc_DangerClose") < strike.index("call ITW_CLASH_LAFS_fnc_Fly")
    assert '["BREAKOFF","lafs-danger-close"]' in strike
    assert "_jtac" in strike


def test_a_hal_sortie_keeps_hals_limits_and_returns_like_the_heli_orbit():
    sortie = function_body(BRIDGE, "ITW_CLASH_LAFS_fnc_HALSortie")
    for needle in ['"RydHQ_MIA"', '"Break"', '"ITW_CLASH_Withdrawing"', '"Busy" + str _group',
                   "ITW_CLASH_LAFSMaxDamage", "ITW_CLASH_LAFSMinFuel", "ITW_CLASH_LAFSPasses"]:
        assert needle in sortie, needle
    assert 'private _alive = !(_reason in ["lost","released"]);' in sortie
    assert "[_alive,_reason]" in sortie
    wants = function_body(BRIDGE, "ITW_CLASH_LAFS_fnc_WantsSortie")
    assert '(vehicle _target) isKindOf "Air"' in wants
    assert "isPlayer (leader _group)" in wants


def test_goattair_hands_the_sortie_to_the_bridge_first():
    branch = GOATTAIR.index("if (_clashLAFS) then")
    assert GOATTAIR.index("_clashLAFS = (") < branch < GOATTAIR.index("if (_clashHeli) then")
    assert "[_unitG,_Trg,_flight] call ITW_CLASH_LAFS_fnc_WantsSortie" in GOATTAIR
    assert "call ITW_CLASH_LAFS_fnc_HALSortie;" in GOATTAIR


def test_only_a_live_bomb_pass_goes_to_lafs():
    run = function_body(STRIKE, "ITW_CLASH_SupportsStrike_fnc_Run")
    hook = run[run.index("private _result = [];"):run.index("if (_result isEqualTo []) then {")]
    assert '_flavor isEqualTo "BOMB"' in hook
    assert '!(_support getOrDefault ["test",false])' in hook
    assert "[_support,_veh,_group] call ITW_CLASH_LAFS_fnc_StrikePass;" in hook
    # [] from the bridge: the C.L.A.S.H. pass flies as before.
    fallback = run[run.index("if (_result isEqualTo []) then {"):]
    assert "ITW_CLASH_SupportsStrike_fnc_GuidedPass" in fallback
    assert "ITW_CLASH_SupportsStrike_fnc_UnguidedPass" in fallback
    strike = function_body(BRIDGE, "ITW_CLASH_LAFS_fnc_StrikePass")
    assert "if !(call ITW_CLASH_LAFS_fnc_Ready) exitWith {[]};" in strike
    assert '["DONE",format ["lafs-%1-%2",toLowerANSI _mission,_fired]]' in strike


def test_init_loads_the_bridge():
    init = text(MISSION / "init.sqf")
    assert 'call compile preprocessFileLineNumbers "ITW_CLASH_LAFSBridge.sqf";' in init
    assert init.index('"ITW_CLASH_HeliAttack.sqf";') < init.index('"ITW_CLASH_LAFSBridge.sqf";')


def test_only_a_fresh_contact_is_handed_over_as_the_vehicle():
    """Hark, 2026-11-03: LAFS_Fixes steers bombs at the live vehicle, which
    C.L.A.S.H.'s own pass never did without the jet acquiring it. A contact
    older than the limit goes as its reported position."""
    assert '"ITW_CLASH_LAFSContactMaxAge",60' in BRIDGE
    strike = function_body(BRIDGE, "ITW_CLASH_LAFS_fnc_StrikePass")
    assert 'private _age = time - (_record getOrDefault ["seenAt",-1e10]);' in strike
    assert "if (_age <= ITW_CLASH_LAFSContactMaxAge) then {vehicle _entity} else {objNull}" in strike
    assert '_record getOrDefault ["position",[]]' in strike
    # Our own picture, not the truth: danger close and the pick read the report.
    assert "[_side,_x#0,_mission,_jtac] call ITW_CLASH_LAFS_fnc_DangerClose" in strike
    assert "(_x#0) distance2D _aim" in strike
    assert "getPosATL _x" not in strike
    assert "[_object,_reported] select (isNull _object)" in strike


def test_every_seat_is_read_and_inert_stores_are_not_weapons():
    """The pook Su-24, Su-30M and MiG-31 hang pylons on the navigator's seat,
    which `weapons` alone does not show for a plane's other seats. The
    LAFS_Fixes plane runs read every seat and fire from the owning one, so the
    bridge reads every seat too, and a store that does no damage is skipped."""
    loadout = function_body(BRIDGE, "ITW_CLASH_LAFS_fnc_Loadout")
    assert "[[-1]] + allTurrets [_veh,false]" in loadout
    assert "{_weapons append (_veh weaponsTurret _x)} forEach _seats;" in loadout
    assert "compatibleMagazines _weapon" in loadout
    assert '"pylonWeapon"' in loadout
    assert '"indirectHit"' in loadout and ">= 5" in loadout


def test_a_class_lafs_cannot_fire_goes_back_to_the_clash_path():
    """Any class that comes back from a LAFS run alive, its target alive and
    nothing fired joins the list and flies the C.L.A.S.H. or HAL path. The
    list starts empty: the Su-24 that once needed it fires from its own seat."""
    assert '"ITW_CLASH_LAFSNoFire",createHashMap]' in BRIDGE
    assert "pook_su24" not in code_only(BRIDGE.split("ITW_CLASH_LAFS_fnc_Log")[0])
    mission = function_body(BRIDGE, "ITW_CLASH_LAFS_fnc_Mission")
    assert "ITW_CLASH_LAFSNoFire getOrDefault [typeOf _veh,[]]" in mission
    for name in ["PlaneBomb", "PlaneRockets", "PlaneGun", "HeliRockets"]:
        assert f'!("{name}" in _noFire)' in mission, name
    learn = function_body(BRIDGE, "ITW_CLASH_LAFS_fnc_LearnNoFire")
    assert '_why isNotEqualTo "done" || {_shots > 0} || {isNull _veh} || {!alive _veh}' in learn
    assert "isNull _target || {!alive _target}" in learn
    fly = function_body(BRIDGE, "ITW_CLASH_LAFS_fnc_Fly")
    assert "[_veh,_mission,_why,_shots,_target] call ITW_CLASH_LAFS_fnc_LearnNoFire;" in fly
    # Nothing LAFS can fly hands the strike back to the C.L.A.S.H. pass.
    strike = function_body(BRIDGE, "ITW_CLASH_LAFS_fnc_StrikePass")
    assert strike.index('if (_mission isEqualTo "") exitWith {') < strike.index("call ITW_CLASH_LAFS_fnc_Fly")


def test_the_garage_frame_handler_cannot_run_on_or_fail_every_frame():
    """2026-11-02 RPT: 143,270 errors over two hours from a pylon with no
    UIposition and a frame handler nobody removed when the garage closed."""
    garage = (MISSION / "ITW_Garage.sqf").read_bytes().decode("utf-8").replace("\r", "")
    assert "if (count _offset < 2) then {_offset = [0,0]};" in garage
    close = garage.index('waitUntil {isNull _display || {isNil "ITW_PylonVeh" || {isNull ITW_PylonVeh}}};')
    removed = garage.index('["DCON_Garage_FrameEvent", "onEachFrame"] call BIS_fnc_removeStackedEventHandler;', close)
    assert removed < garage.index("ctrlDelete (_x select 0);", close)
