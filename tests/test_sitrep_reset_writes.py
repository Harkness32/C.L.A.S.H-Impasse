"""Nothing HAL resets each cycle is written on the commander alone (2026-11-23).

HAL's situation report copies 134 of the commander's variables back from the
side's globals on every cycle (HQSitRepB.sqf, inside its while loop). A value
CLASH sets only on the commander lasts until the next cycle. That has now bitten
three times: recon exclusions, ammo helicopters (RydHQ_AmmoDrop) and bought CAS
(RydHQ_RCAS / RydHQ_RCAP). This test reads HAL's own list and fails on any new
commander-only write to it.

Variables HAL writes itself during a cycle (ASupportedG, DefSpot, Garrison and
the like) are per-cycle state by design and are left out. What remains must go
through CommanderParity (SetConstraintMembership or SetValue), write the global
next to the commander, or be listed below with the reason it is safe.
"""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MISSION = ROOT / "13715765820790864929_legacy"
HAL = ROOT / "NR6 Hal" / "addons" / "nr6_hal"

REVIEWED = {
    # Widened around one native scan, then put back.
    ("PlayerDemandReservationHardening", "RydHQ_ExMedic"),
    # The admission is followed by SyncIncluded, which writes RydHQB_Included.
    ("DualHALCheckbook", "RydHQ_Included"),
}


def strip(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", lambda m: "\n" * m.group(0).count("\n"), text, flags=re.S)
    return re.sub(r"//[^\n]*", " ", text)


def reset_every_cycle() -> set[str]:
    sitrep = (HAL / "HAL" / "HQSitRepB.sqf").read_text(encoding="utf-8", errors="replace")
    loop = sitrep[sitrep.index("while {true} do"):]
    reset = set(re.findall(r'_HQ setVariable \["(RydHQ_\w+)",RydHQB_\w+\]', loop))
    written_by_hal = set()
    for path in HAL.rglob("*.sqf"):
        if "HQSitRep" in path.name:
            continue
        written_by_hal |= set(re.findall(r'setVariable\s*\[\s*"(RydHQ_\w+)"', path.read_text(encoding="utf-8", errors="replace")))
    return reset - written_by_hal


def test_hal_still_resets_from_globals_inside_its_loop():
    resets = reset_every_cycle()
    for name in ["RydHQ_AmmoDrop", "RydHQ_RCAS", "RydHQ_RCAP", "RydHQ_NoRecon", "RydHQ_RestDecoy"]:
        assert name in resets, name


def test_no_commander_only_write_to_a_variable_hal_resets():
    resets = reset_every_cycle()
    offenders = []
    for path in sorted(MISSION.glob("ITW_CLASH_*.sqf")):
        lines = strip(path.read_text(encoding="utf-8", errors="replace")).split("\n")
        module = path.stem[len("ITW_CLASH_"):]
        for i, line in enumerate(lines):
            for name in re.findall(r'setVariable\s*\[\s*"(RydHQ_\w+)"', line):
                if name not in resets or (module, name) in REVIEWED:
                    continue
                around = "\n".join(lines[max(0, i - 6):i + 8])
                if (
                    "CommanderParity_fnc_SetConstraintMembership" in around
                    or "CommanderParity_fnc_SetValue" in around
                    or "RydHQB_" in around
                    or "missionNamespace setVariable" in around
                ):
                    continue
                offenders.append(f"{module}:{i + 1} {name}")
    assert offenders == []


def test_hal_typo_no_longer_empties_blufor_cas_lists():
    sitrep = (HAL / "HAL" / "HQSitRepB.sqf").read_text(encoding="utf-8", errors="replace")
    assert 'if (isNil ("RydHQB_RCASB")) then {RydHQB_RCAS = []};' in sitrep
    assert 'if (isNil ("RydHQB_RCAPB")) then {RydHQB_RCAP = []};' in sitrep
    parity = strip((MISSION / "ITW_CLASH_CommanderParity.sqf").read_text(encoding="utf-8"))
    assert 'if (isNil "RydHQB_RCASB") then {RydHQB_RCASB = true};' in parity
    assert 'if (isNil "RydHQB_RCAPB") then {RydHQB_RCAPB = true};' in parity
    assert "ITW_CLASH_CommanderParityVersion = 5;" in parity


def test_bought_cas_goes_through_parity():
    gen = strip((MISSION / "ITW_CLASH_ForceGeneration.sqf").read_text(encoding="utf-8"))
    assert '[_group,["RCAS","RCAP"],true] call ITW_CLASH_CommanderParity_fnc_SetConstraintMembership;' in gen
    assert '[_group,["RCAS"],true] call ITW_CLASH_CommanderParity_fnc_SetConstraintMembership;' in gen
    assert '[_group,["RCAP","RCAS"],true] call ITW_CLASH_CommanderParity_fnc_SetConstraintMembership;' in gen
    assert "ITW_CLASH_ForceGenerationVersion = 6;" in gen


def test_single_values_write_the_side_global_too():
    parity = strip((MISSION / "ITW_CLASH_CommanderParity.sqf").read_text(encoding="utf-8"))
    start = parity.index("ITW_CLASH_CommanderParity_fnc_SetValue = {")
    body = parity[start:parity.index("\n};", start)]
    assert '_hq setVariable ["RydHQ_" + _suffix,_value];' in body
    assert "missionNamespace setVariable [_prefix + _suffix,_value];" in body
    for name in ["ITW_CLASH_GTFO.sqf", "ITW_CLASH_GTFO_Bookkeeping.sqf"]:
        source = strip((MISSION / name).read_text(encoding="utf-8"))
        assert '[ITW_CLASH_HALHQ,"RestDecoy",ITW_CLASH_GTFO_RestDecoy] call ITW_CLASH_CommanderParity_fnc_SetValue;' in source, name
