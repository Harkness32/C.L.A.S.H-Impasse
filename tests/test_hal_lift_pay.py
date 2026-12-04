"""A lift HAL queued for a player carrier pays like one the player asked for.

Hark, 2026-11-07: "droppoed off some guys didnt get paid". The 20:33 game's
UH-1Y lift of Alpha 1-6 ended as a HAL contract (hal-scargo-pending-cleared,
EMBARKED); Austerity paid TRANSPORT_LIFT only for task-menu requests.
"""

from pathlib import Path

MISSION = Path(__file__).resolve().parents[1] / "13715765820790864929_legacy"
BRIDGE = (MISSION / "ITW_CLASH_PlayerTransportNativeBridge.sqf").read_text(encoding="utf-8")
AUSTERITY = (MISSION / "ITW_CLASH_Austerity.sqf").read_text(encoding="utf-8")


def test_versions():
    assert "ITW_CLASH_PlayerTransportNativeBridgeVersion = 9;" in BRIDGE
    assert "ITW_CLASH_AusterityVersion = 4;" in AUSTERITY
    assert "halLiftsPay=true" in BRIDGE
    assert "halLifts=true" in AUSTERITY


def test_only_hals_own_finished_delivery_is_recorded():
    end = BRIDGE[BRIDGE.index("ITW_CLASH_PlayerTransport_fnc_EndObservedHALContract = {"):]
    end = end[:end.index('["hal-contract-ended",[')]
    assert '_state isEqualTo "EMBARKED"' in end
    assert '(_reason find "hal-scargo-pending-cleared") == 0' in end
    assert "ITW_CLASH_PlayerTransport_fnc_RecordDelivery" in end
    # The deferred path waits for the squad to leave the carrier first.
    assert end.index("if (_aboard) exitWith") < end.index("fnc_RecordDelivery")
    assert '_contract set ["embarkedFrom",getPosATL _carrier];' in BRIDGE


def test_a_delivery_needs_a_living_squad_a_real_trip_and_a_human_crew():
    fn = BRIDGE[BRIDGE.index("ITW_CLASH_PlayerTransport_fnc_RecordDelivery = {"):]
    fn = fn[:fn.index("ITW_CLASH_PlayerTransport_fnc_EndObservedHALContract = {")]
    assert "if (_living isEqualTo []) exitWith {false};" in fn
    assert '"ITW_CLASH_PlayerTransportDeliveryRadius",1500' in BRIDGE
    assert '"ITW_CLASH_PlayerTransportDeliveryGain",1000' in BRIDGE
    assert "_left <= ITW_CLASH_PlayerTransportDeliveryRadius" in fn
    assert "_gained >= ITW_CLASH_PlayerTransportDeliveryGain" in fn
    assert "isPlayer _x && {!(_x in units _group)}" in fn
    assert "if (_crew isEqualTo []) exitWith {false};" in fn
    assert fn.index("if (!_delivered) exitWith {false};") < fn.index("ITW_CLASH_PlayerTransportDeliveries set")


def test_austerity_pays_it_once_at_the_lift_price():
    sweep = AUSTERITY[AUSTERITY.index("ITW_CLASH_Austerity_fnc_SweepHALLifts = {"):]
    sweep = sweep[:sweep.index("};\n\n")]
    assert 'isNil "ITW_CLASH_PlayerTransportDeliveries"' in sweep
    assert 'ITW_CLASH_AusterityJobPay getOrDefault ["TRANSPORT_LIFT",0]' in sweep
    assert "ITW_CLASH_Austerity_fnc_PayOnce" in sweep
    assert "call ITW_CLASH_Austerity_fnc_SweepHALLifts;" in AUSTERITY
