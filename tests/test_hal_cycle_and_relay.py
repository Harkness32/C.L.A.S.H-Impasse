"""HAL reacts faster: its planning cycle is capped, and contacts are shared on
HAL's own 20 s clock instead of once a cycle.

Hark, 2026-11-06: "3 and 4 seem the most useful". RYD_StatusQuo waits
(groups x 5) + ((10 + groups) / (0.5 + Reflex)) x CommDelay seconds between
planning passes (HAC_fnc2.sqf:1097): 220-290 s for the US in the 2026-11-02
and 11-03 games. HAL_Rev shares contacts every 20 s, but only from the list
that pass rebuilds.
"""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MISSION = ROOT / "13715765820790864929_legacy"


def text(name: str) -> str:
    return (MISSION / name).read_bytes().decode("utf-8").replace("\r", "")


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


CAP = code_only(text("ITW_CLASH_HALCycleCap.sqf"))
RELAY = code_only(text("ITW_CLASH_ContactRelay.sqf"))
INIT = text("init.sqf")


def test_the_cap_goes_in_front_of_hals_own_delay_write():
    assert '"""RydHQ_myDelay"""' in CAP
    assert '((count _hits) != 1) exitWith {["anchor-not-unique"' in CAP
    insert = ' _HQ setVariable [""ITW_CLASH_HALCycleUncapped"",_delay]; _delay = _delay min ITW_CLASH_HALCycleCapActive;'
    assert insert in CAP
    # The statement it precedes is HAL's own write, with the computation just before.
    assert '(_statement find "setVariable") < 0 || {(_statement find "_HQ") < 0}' in CAP
    assert '(_before find "_delay") < 0' in CAP


def test_the_cap_is_all_or_nothing_and_leaves_hal_alone_on_any_doubt():
    for reason in ["statusquo-missing", "anchor-not-unique", "statement-not-found",
                   "statement-shape", "recompile-failed", "verification-failed"]:
        assert f'["{reason}"' in CAP, reason
    assert CAP.index('"verification-failed"') < CAP.index("RYD_StatusQuo = _compiled;")
    assert "already-patched" in CAP
    assert "nr6Untouched=true" in CAP


def test_the_cap_composes_with_the_native_sf_fix_and_can_be_turned_off():
    assert CAP.index('"ITW_CLASH_HALNativeSFFixFinished"') < CAP.index("toString RYD_StatusQuo")
    assert '"ITW_CLASH_HALCycleCap",120' in CAP
    assert "ITW_CLASH_HALCycleCapActive = [1e10,ITW_CLASH_HALCycleCap] select ITW_CLASH_HALCycleCapEnabled;" in CAP
    assert CAP.index("ITW_CLASH_HALCycleCapActive =") < CAP.index("RYD_StatusQuo = _compiled;")


def test_the_relay_shares_only_what_groups_know_at_hals_threshold():
    passing = function_body(RELAY, "ITW_CLASH_ContactRelay_fnc_Pass")
    assert "(_group knowsAbout _enemy) >= ITW_CLASH_ContactRelayKnowledge" in passing
    assert '"ITW_CLASH_ContactRelayKnowledge",0.05' in RELAY
    assert '"ITW_CLASH_ContactRelayLevel",2' in RELAY
    assert "((vehicle leader _x) distance _enemy) <= ITW_CLASH_ContactRelayRadius" in passing
    assert "(_x knowsAbout _enemy) < ITW_CLASH_ContactRelayLevel" in passing
    assert "_x reveal [_enemy,ITW_CLASH_ContactRelayLevel];" in passing
    # Never an order, never HAL's list.
    for needle in ["addWaypoint", "RydHQ_KnEnemies", "doMove", "setVariable [\"Busy"]:
        assert needle not in RELAY, needle


def test_the_relay_leaves_players_out_and_runs_on_hals_clock():
    groups = function_body(RELAY, "ITW_CLASH_ContactRelay_fnc_Groups")
    assert "!isPlayer leader _x" in groups
    assert '"ITW_CLASH_ContactRelayPeriod",20' in RELAY
    assert '"RydxHQ_NEAware",1500' in RELAY


def test_init_loads_both():
    assert '[] execVM "ITW_CLASH_HALCycleCap.sqf";' in INIT
    assert '[] execVM "ITW_CLASH_ContactRelay.sqf";' in INIT
