"""One log line per destroyed AI vehicle (2026-12-04, Hark: "Build the death log").

docs/PROSECUTE_DESIGN.md section 8. Nothing in the logs said where a vehicle was
when it died, what killed it or from how far, so RED hunting, HAL's attack
waypoints, capture orders, the route and plain attrition all fitted the deaths
equally well. Observation only: it orders nothing.
"""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "13715765820790864929_legacy" / "ITW_CLASH_CombatDiagnostics.sqf").read_text(encoding="utf-8")
CODE = re.sub(r"//[^\n]*", " ", re.sub(r"/\*.*?\*/", " ", SOURCE, flags=re.S))


def body_of(name: str) -> str:
    start = CODE.index(f"{name} = {{")
    depth = 0
    i = CODE.index("{", start)
    while True:
        if CODE[i] == "{":
            depth += 1
        elif CODE[i] == "}":
            depth -= 1
            if depth == 0:
                return CODE[start:i + 1]
        i += 1


DEATH = body_of("ITW_CLASH_Diag_fnc_VehicleDeath")


def test_it_hooks_every_kill_and_can_be_switched_off():
    assert "ITW_CLASH_CombatDiagnosticsVersion = 5;" in CODE
    assert 'addMissionEventHandler ["EntityKilled",{' in CODE
    assert "if (ITW_CLASH_CombatDiagnosticsVehicleDeaths) then {" in CODE
    assert 'getVariable [\n    "ITW_CLASH_CombatDiagnosticsVehicleDeaths",true\n]' in CODE
    assert "vehicleDeathLog=%6" in CODE


def test_only_vehicles_and_never_a_players():
    assert '_killed isKindOf "LandVehicle" || {_killed isKindOf "Air"} || {_killed isKindOf "Ship"}' in DEATH
    assert "isPlayer _x" in DEATH


def test_it_records_what_separates_the_explanations():
    for piece in [
        "round (_shooterVehicle distance _killed)",   # killed from close or far
        "typeOf _shooterVehicle",                      # by what
        "round (_pos distance2D _wpPos)",              # on its waypoint or off it
        "combatMode _group",                           # RED or not
        '"Capt" + _gid',                               # capture order
        '"RydHQ_WaitingTarget"',                       # HAL attack target
        '_hq getVariable ["RydHQ_Front",locationNull]',  # inside the front
        "ITW_CLASH_Generation_fnc_ActiveObjectiveIds",  # near an objective
        "round (speed _killed)",
    ]:
        assert piece in DEATH, piece
    assert '"vehicle-death"' in DEATH


def test_it_orders_nothing():
    for command in ["doMove", "doStop", "setCombatMode", "addWaypoint", "setVariable", "disableAI", "reveal"]:
        assert command not in DEATH, command


def test_a_crewless_vehicle_still_logs():
    assert '"<no-crew>"' in DEATH
