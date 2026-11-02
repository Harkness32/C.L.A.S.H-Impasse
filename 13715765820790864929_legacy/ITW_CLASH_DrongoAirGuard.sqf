/*
    Drongo's Air Ops and the commanders must not share an aircraft.

    DAO registers every crewed aircraft it finds. An airborne plane holding
    fewer than two waypoints is sent to loiter where it is: DAO_fnc_AILoiter
    replaces the group's waypoints with its own orbit at LIMITED, enables every
    AI feature again, and goes on setting the group's speed and combat mode for
    as long as the aircraft lives.

    A support aircraft holds one waypoint, so the JTF vs AFRF run of 2026-11-01
    lost every AFRF fixed-wing sortie this way: all 8 strikes and 4 UAVs flew
    circles over their spawn point until they timed out, and the CAP the ETB
    bought for 40 fought at LIMITED and GREEN. The US lost none only because its
    UAV is a helicopter, which DAO does not loiter, and it never held an airfield.

    daoIgnore is DAO's own list and RegisterAircraft reads it first, so the rest
    of the mod (SAMs, radars) is left alone. It takes classes, not objects:
    DAO_fnc_Ignore runs isKindOf over the list, and an object there is an error.
*/

if (!isServer) exitWith {false};

ITW_CLASH_DrongoAirGuardVersion = 1;

if (!isClass (configFile >> "CfgPatches" >> "DrongosAirOps")) exitWith {
    diag_log "CLASH BOOT | drongo-air-guard | mod not loaded";
    false
};

ITW_CLASH_DrongoAirGuard_fnc_Ignore = {
    params ["_vehicle"];
    if (isNil "daoIgnore" || {!(_vehicle isKindOf "Air")}) exitWith {};
    if ((daoIgnore pushBackUnique (typeOf _vehicle)) >= 0) then {
        diag_log format ["CLASH OBS | dual-hal-drongo-air-ignored | %1",typeOf _vehicle];
    };
};

addMissionEventHandler ["EntityCreated",{_this call ITW_CLASH_DrongoAirGuard_fnc_Ignore}];

// DAO assigns daoIgnore a moment into the mission, so anything already flying
// is added once it exists. Its DAO_ScriptOverride module means it never will.
[] spawn {
    scriptName "ITW_CLASH_DrongoAirGuardBoot";
    waitUntil {sleep 0.1; !isNil "daoIgnore" || {time > 300}};
    if (isNil "daoIgnore") exitWith {
        diag_log "CLASH BOOT | drongo-air-guard | daoIgnore never appeared";
    };
    {[_x] call ITW_CLASH_DrongoAirGuard_fnc_Ignore} forEach vehicles;
    diag_log format ["CLASH BOOT | drongo-air-guard-ready | version=%1",ITW_CLASH_DrongoAirGuardVersion];
};

true
