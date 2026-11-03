"""Hark, 2026-11-01: bite-back waves also drop troops from Ospreys. A tiltrotor is
a Plane to the engine, so it has to be named to the wave's helicopter part.
"""

import re
from pathlib import Path

MISSION = Path(__file__).resolve().parents[1] / "13715765820790864929_legacy"
CORE = (MISSION / "ITW_CLASH_Supports.sqf").read_bytes().decode("utf-8")
AIRBORNE = (MISSION / "ITW_CLASH_SupportsAirborne.sqf").read_bytes().decode("utf-8")


def body(text, name):
    match = re.search(r"^" + re.escape(name) + r" = \{\n.*?^\};\n", text, re.S | re.M)
    assert match, name
    return match.group(0)


def test_versions():
    assert "ITW_CLASH_SupportsVersion = 16;" in CORE
    assert "ITW_CLASH_SupportsAirborneVersion = 8;" in AIRBORNE


def test_a_tiltrotor_is_a_vtol_plane_and_a_c130_is_not():
    tiltrotor = body(CORE, "ITW_CLASH_Supports_fnc_IsTiltrotor")
    assert '_class isKindOf "Plane"' in tiltrotor
    assert '>> "vtol") > 0' in tiltrotor
    assert '>> "vtol") == 0' in body(CORE, "ITW_CLASH_Supports_fnc_IsAirdropPlane")


def test_the_wave_rolls_the_side_own_tiltrotor_and_a_side_without_one_stays_on_helicopters():
    carrier = body(CORE, "ITW_CLASH_Supports_fnc_WaveCarrier")
    assert '[_side,"PLANE"] call ITW_CLASH_Supports_fnc_Classes' in carrier
    assert "ITW_CLASH_Supports_fnc_CargoSeats) >= 4" in carrier
    assert '_tiltrotors isEqualTo [] || {(random 1) >= ITW_CLASH_SupportsBiteBackVTOLChance}) exitWith {""}' in carrier
    assert "selectRandom _tiltrotors" in carrier


def test_only_the_troop_part_of_a_wave_asks_for_one():
    wave = body(CORE, "ITW_CLASH_Supports_fnc_LaunchWave")
    assert 'if (_flavor in ITW_CLASH_SupportsDropFlavors) then {[_side] call ITW_CLASH_Supports_fnc_WaveCarrier} else {""}' in wave
    assert '[_context,_flavor,_index,"HOLD",_squads,_carrier] call ITW_CLASH_Supports_fnc_DirectPick' in wave


def test_the_named_carrier_replaces_the_pick_before_seats_and_route_are_read():
    pick = body(CORE, "ITW_CLASH_Supports_fnc_DirectPick")
    named = pick.index('if (_carrier isNotEqualTo "") then {_class = _carrier};')
    assert named < pick.index('if (_class isEqualTo "") exitWith')
    assert named < pick.index("ITW_CLASH_Supports_fnc_Route")
    assert named < pick.index("ITW_CLASH_Supports_fnc_CargoSeats")


def test_a_tiltrotor_keeps_its_own_height_on_a_helicopter_run():
    run = body(AIRBORNE, "ITW_CLASH_SupportsAirborne_fnc_Run")
    assert "case ([_class] call ITW_CLASH_Supports_fnc_IsTiltrotor): {ITW_CLASH_SupportsAirborneVTOLHeight};" in run
    assert "default {ITW_CLASH_SupportsAirborneHeliHeight};" in run
    assert '["ITW_CLASH_SupportsAirborneVTOLHeight",100]' in AIRBORNE
