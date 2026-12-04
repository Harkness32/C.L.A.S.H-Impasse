if (!isServer) exitWith {false};
if (missionNamespace getVariable ["ITW_CLASH_HALCycleCapStarted",false]) exitWith {
    missionNamespace getVariable ["ITW_CLASH_HALCycleCapReady",false]
};
ITW_CLASH_HALCycleCapStarted = true;
ITW_CLASH_HALCycleCapReady = false;
ITW_CLASH_HALCycleCapVersion = 1;
scriptName "ITW_CLASH_HALCycleCap";

/*
    HAL thinks once every four to five minutes in a full game.

    RYD_StatusQuo ends each planning pass by waiting
        (groups x 5) + ((10 + groups) / (0.5 + Reflex)) x CommDelay
    seconds (HAC_fnc2.sqf:1097) before the next one. Attack orders, the
    known-enemy list and everything the dispatcher decides from it happen once
    per pass. With the 35-44 groups the US fields that is 220-290 s, exactly
    what the preflight's halCycle measured in the 2026-11-02 and 11-03 games;
    Russia's 22-35 groups run 155-185 s. Reflex and CommDelay only scale the
    second term, so HAL's own settings cannot shorten the first.

    Hark, 2026-11-06: "3 and 4 seem the most useful". The wait is capped at
    ITW_CLASH_HALCycleCap seconds (120 to start). One statement goes in front
    of HAL's own `RydHQ_myDelay` write: it keeps the uncapped figure on the
    HQ for the log and takes the smaller of the two. Everything else in the
    pass, and every sub-timer inside the wait, is HAL's as it was.

    Same all-or-nothing shape as the other runtime patches: the function's own
    source is read, the one anchor must occur exactly once, the result is
    recompiled and checked before it replaces RYD_StatusQuo. Anything off and
    this logs and leaves HAL's timing alone. It waits for the native SF fix,
    which recompiles RYD_StatusQuo too, so the two edits compose instead of
    racing. ITW_CLASH_HALCycleCapActive is read on every pass, so setting it to
    1e10 turns the cap off live.

    Cost: the full planning pass runs about twice as often in a big game. CLASH
    timers counted in HAL cycles read RydHQ_myDelay and keep their floors (the
    air picture's 480 s denial minimum).
*/

ITW_CLASH_HALCycleCapEnabled = missionNamespace getVariable ["ITW_CLASH_HALCycleCapEnabled",true];
ITW_CLASH_HALCycleCap = missionNamespace getVariable ["ITW_CLASH_HALCycleCap",120];
ITW_CLASH_HALCycleCapLogEvery = missionNamespace getVariable ["ITW_CLASH_HALCycleCapLogEvery",600];
// Defined before the patch can run: the patched pass reads it every cycle.
ITW_CLASH_HALCycleCapActive = [1e10,ITW_CLASH_HALCycleCap] select ITW_CLASH_HALCycleCapEnabled;

ITW_CLASH_HALCycleCap_fnc_Log = {
    params ["_event",["_payload",[]]];
    if (!isNil "ITW_CLASH_fnc_Log") then {
        ["hal-cycle-" + _event,_payload] call ITW_CLASH_fnc_Log;
    } else {
        diag_log format ["CLASH HAL CYCLE | %1 | %2",_event,_payload];
    };
};

private _fail = {
    params ["_reason",["_details",[]]];
    diag_log format [
        "CLASH BOOT | WARNING | hal-cycle-cap-failed | reason=%1 details=%2 | HAL keeps its own cycle",
        _reason,_details
    ];
    false
};

if (!ITW_CLASH_HALCycleCapEnabled) exitWith {
    diag_log "CLASH BOOT | hal-cycle-cap-ready | version=1 enabled=false";
    false
};

private _deadline = diag_tickTime + 120;
waitUntil {sleep 0.1; !isNil "RYD_StatusQuo" || {diag_tickTime >= _deadline}};
if (isNil "RYD_StatusQuo" || {!(RYD_StatusQuo isEqualType {})}) exitWith {
    ["statusquo-missing",[]] call _fail
};
// The native SF fix recompiles RYD_StatusQuo; edit on top of its result.
private _sfDeadline = diag_tickTime + 120;
waitUntil {
    sleep 0.1;
    (missionNamespace getVariable ["ITW_CLASH_HALNativeSFFixFinished",false])
    || {diag_tickTime >= _sfDeadline}
};

private _source = toString RYD_StatusQuo;
if ((_source find "ITW_CLASH_HALCycleCapActive") >= 0) exitWith {
    ITW_CLASH_HALCycleCapReady = true;
    diag_log "CLASH BOOT | hal-cycle-cap-ready | version=1 patched=false reason=already-patched";
    true
};

// The anchor: HAL's one write of RydHQ_myDelay, right after it computes the wait.
private _anchor = """RydHQ_myDelay""";
private _hits = [];
private _scan = 0;
while {true} do {
    private _hit = (_source select [_scan]) find _anchor;
    if (_hit < 0) exitWith {};
    _hits pushBack (_scan + _hit);
    _scan = _scan + _hit + (count _anchor);
};
if ((count _hits) != 1) exitWith {["anchor-not-unique",[count _hits]] call _fail};
private _at = _hits#0;
// The statement it sits in starts after the previous semicolon, and has to be
// the wait's own: HAL computes _delay in the statement just before.
private _before = _source select [(_at - 400) max 0,(_at min 400)];
private _semicolon = -1;
{
    if (_x isEqualTo ";") then {_semicolon = _forEachIndex};
} forEach (_before splitString "");
if (_semicolon < 0 || {(_before find "_delay") < 0}) exitWith {
    ["statement-not-found",[_before select [(count _before - 120) max 0]]] call _fail
};
private _insertAt = ((_at - 400) max 0) + _semicolon + 1;
private _statement = _source select [_insertAt,(_at - _insertAt) + 40];
if ((_statement find "setVariable") < 0 || {(_statement find "_HQ") < 0}) exitWith {
    ["statement-shape",[_statement]] call _fail
};

private _patched = (_source select [0,_insertAt])
    + " _HQ setVariable [""ITW_CLASH_HALCycleUncapped"",_delay]; _delay = _delay min ITW_CLASH_HALCycleCapActive;"
    + (_source select [_insertAt]);
private _compiled = compile _patched;
if !(_compiled isEqualType {}) exitWith {["recompile-failed",[]] call _fail};
private _verify = toString _compiled;
if (
    (_verify find "_delay = _delay min ITW_CLASH_HALCycleCapActive") < 0
    || {(_verify find "RydHQ_myDelay") < 0}
    || {(_verify find "RydHQ_KnEnemies") < 0}
) exitWith {["verification-failed",[count _verify]] call _fail};

RYD_StatusQuo = _compiled;
ITW_CLASH_HALCycleCapReady = true;

// What HAL would have waited and what it waits now, per commander.
[] spawn {
    scriptName "ITW_CLASH_HALCycleCapLog";
    while {isNil "ITW_GameOver" || {!ITW_GameOver}} do {
        sleep ITW_CLASH_HALCycleCapLogEvery;
        {
            private _hq = _x;
            if (isNull _hq) then {continue};
            ["sample",[
                str side _hq,
                _hq getVariable ["RydHQ_myDelay",-1],
                _hq getVariable ["ITW_CLASH_HALCycleUncapped",-1],
                count (_hq getVariable ["RydHQ_Friends",[]]),
                ITW_CLASH_HALCycleCapActive
            ]] call ITW_CLASH_HALCycleCap_fnc_Log;
        } forEach (missionNamespace getVariable ["RydxHQ_AllHQ",[]]);
    };
};

diag_log format [
    "CLASH BOOT | hal-cycle-cap-ready | version=%1 patched=true cap=%2 offset=%3 length=%4 sfFixFirst=%5 nr6Untouched=true",
    ITW_CLASH_HALCycleCapVersion,
    ITW_CLASH_HALCycleCap,
    _insertAt,
    count _source,
    missionNamespace getVariable ["ITW_CLASH_HALNativeSFFixFinished",false]
];
true
