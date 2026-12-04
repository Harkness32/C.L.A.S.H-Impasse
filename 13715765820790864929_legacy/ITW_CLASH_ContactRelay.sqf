if (!isServer) exitWith {false};
if (missionNamespace getVariable ["ITW_CLASH_ContactRelayStarted",false]) exitWith {true};
ITW_CLASH_ContactRelayStarted = true;
ITW_CLASH_ContactRelayVersion = 1;
ITW_CLASH_ContactRelayReady = false;

/*
    What one squad sees, its neighbours hear about in seconds, not minutes.

    HAL already shares contacts: every 20 s HAL_Rev (HAL/Rev.sqf) reveals each
    enemy some friendly group knows about to every friendly group within
    RydxHQ_NEAware of it. But the enemies it walks are RydHQ_KnEnemies, which
    RYD_StatusQuo rebuilds once per planning pass (HAC_fnc2.sqf:305), and a
    pass is four to five minutes in a full game. Until then a squad that
    spots something keeps it to itself. The 4-hour 2026-11-02 game logged 248
    close contacts where HAL's HQ knew of an enemy the nearby group did not.

    Hark, 2026-11-06: "3 and 4 seem the most useful". This is HAL_Rev's own
    sharing on its own 20 s clock, read from what groups know now instead of
    from HAL's list: an enemy any group of the side knows at HAL's own
    threshold (knowsAbout 0.05, HAC_fnc2.sqf:271) is revealed at HAL's level
    (2) to the side's other groups within the radius. Nothing is told that no
    one of ours has seen, no order is given, and HAL's list and timing are
    untouched. Player-led groups are left out, so what players see is
    unchanged.
*/

ITW_CLASH_ContactRelayEnabled = missionNamespace getVariable ["ITW_CLASH_ContactRelayEnabled",true];
ITW_CLASH_ContactRelayPeriod = missionNamespace getVariable ["ITW_CLASH_ContactRelayPeriod",20];
ITW_CLASH_ContactRelayRadius = missionNamespace getVariable [
    "ITW_CLASH_ContactRelayRadius",missionNamespace getVariable ["RydxHQ_NEAware",1500]
];
ITW_CLASH_ContactRelayKnowledge = missionNamespace getVariable ["ITW_CLASH_ContactRelayKnowledge",0.05];
ITW_CLASH_ContactRelayLevel = missionNamespace getVariable ["ITW_CLASH_ContactRelayLevel",2];
// A contact this far from the group that knows it is not passed on.
ITW_CLASH_ContactRelayReach = missionNamespace getVariable ["ITW_CLASH_ContactRelayReach",3000];
ITW_CLASH_ContactRelayLogEvery = missionNamespace getVariable ["ITW_CLASH_ContactRelayLogEvery",300];

ITW_CLASH_ContactRelay_fnc_Log = {
    params ["_event",["_payload",[]]];
    if (!isNil "ITW_CLASH_fnc_Log") then {
        ["contact-relay-" + _event,_payload] call ITW_CLASH_fnc_Log;
    } else {
        diag_log format ["CLASH CONTACT RELAY | %1 | %2",_event,_payload];
    };
};

// The side's AI groups with a living leader on the ground or in the air.
ITW_CLASH_ContactRelay_fnc_Groups = {
    params ["_side"];
    allGroups select {
        (side _x) isEqualTo _side
        && {!isNull leader _x}
        && {alive leader _x}
        && {!isPlayer leader _x}
    }
};

/*
    One pass for one side. Returns [groups that knew something, enemies known,
    reveals made].
*/
ITW_CLASH_ContactRelay_fnc_Pass = {
    params ["_side"];
    private _groups = [_side] call ITW_CLASH_ContactRelay_fnc_Groups;
    private _known = [];
    private _sources = 0;
    {
        private _group = _x;
        private _leader = leader _group;
        private _found = false;
        {
            private _enemy = vehicle _x;
            if (
                alive _enemy
                && {!captive _enemy}
                && {(_group knowsAbout _enemy) >= ITW_CLASH_ContactRelayKnowledge}
            ) then {
                _known pushBackUnique _enemy;
                _found = true;
            };
        } forEach (_leader targets [true,ITW_CLASH_ContactRelayReach]);
        if (_found) then {_sources = _sources + 1};
    } forEach _groups;

    private _reveals = 0;
    {
        private _enemy = _x;
        {
            if (
                ((vehicle leader _x) distance _enemy) <= ITW_CLASH_ContactRelayRadius
                && {(_x knowsAbout _enemy) < ITW_CLASH_ContactRelayLevel}
            ) then {
                _x reveal [_enemy,ITW_CLASH_ContactRelayLevel];
                _reveals = _reveals + 1;
            };
        } forEach _groups;
    } forEach _known;
    [_sources,count _known,_reveals]
};

if (!ITW_CLASH_ContactRelayEnabled) exitWith {
    diag_log "CLASH BOOT | contact-relay-ready | version=1 enabled=false";
    false
};

[] spawn {
    scriptName "ITW_CLASH_ContactRelay";
    waitUntil {
        sleep 1;
        missionNamespace getVariable ["ITW_CLASH_DualHALReady",false]
        || {missionNamespace getVariable ["ITW_GameOver",false]}
    };
    private _totals = createHashMap;
    private _nextLog = time + ITW_CLASH_ContactRelayLogEvery;
    while {isNil "ITW_GameOver" || {!ITW_GameOver}} do {
        if (ITW_CLASH_ContactRelayEnabled) then {
            {
                private _side = _x;
                ([_side] call ITW_CLASH_ContactRelay_fnc_Pass) params ["_sources","_enemies","_reveals"];
                private _sum = _totals getOrDefault [str _side,[0,0,0,0]];
                _totals set [str _side,[
                    (_sum#0) + 1,(_sum#1) max _sources,(_sum#2) max _enemies,(_sum#3) + _reveals
                ]];
            } forEach ([
                missionNamespace getVariable ["ITW_PlayerSide",west],
                missionNamespace getVariable ["ITW_EnemySide",east]
            ] arrayIntersect [west,east,resistance]);
        };
        if (time >= _nextLog) then {
            _nextLog = time + ITW_CLASH_ContactRelayLogEvery;
            {
                // [side, passes, most groups knowing something, most enemies known, reveals]
                ["sample",[_x] + _y] call ITW_CLASH_ContactRelay_fnc_Log;
            } forEach _totals;
            _totals = createHashMap;
        };
        sleep ITW_CLASH_ContactRelayPeriod;
    };
};

ITW_CLASH_ContactRelayReady = true;
diag_log format [
    "CLASH BOOT | contact-relay-ready | version=%1 period=%2 radius=%3 knowledge=%4 level=%5 reach=%6 playersExcluded=true halUntouched=true",
    ITW_CLASH_ContactRelayVersion,
    ITW_CLASH_ContactRelayPeriod,
    ITW_CLASH_ContactRelayRadius,
    ITW_CLASH_ContactRelayKnowledge,
    ITW_CLASH_ContactRelayLevel,
    ITW_CLASH_ContactRelayReach
];
true
