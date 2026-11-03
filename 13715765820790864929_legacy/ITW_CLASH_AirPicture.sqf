#include "defines.hpp"

if (!isServer) exitWith {false};
if (missionNamespace getVariable ["ITW_CLASH_AirPictureStarted",false]) exitWith {true};
if (isNil "ITW_CLASH_DualHAL_fnc_IsAntiArmourAmmo") exitWith {
    diag_log "CLASH BOOT | WARNING | air-picture-anti-armour-test-missing | air picture not started";
    false
};

ITW_CLASH_AirPictureStarted = true;
ITW_CLASH_AirPictureVersion = 7;
ITW_CLASH_AirPictureReady = false;

/*
    The air picture: observation only.

    HAL refreshes its enemy lists once per cycle (3-6 minutes), which is far
    too slow for a jet over the rear - in the 2026-09-25 peer run a Black Wasp
    worked BLUFOR's helicopters and no air request was ever raised. This file
    runs HAL's OWN "known enemy" test (HAC_fnc2.sqf:262-306, knowsAbout >= 0.05
    against the side's own units) on a 5-second clock, for enemy aircraft only,
    and publishes what it sees. HAL's cycle is untouched and there is no cheat
    vision: an aircraft nobody has seen is not in the picture.

    It emits a signal and nothing else. It never opens a demand, buys, tasks or
    moves anything: ThreatCoverage turns the signal into a counter-air demand,
    and the ETB only ever sees that demand.

    It also owns classification from the vehicle itself, because HAL's
    categories are wrong often enough to count threats with: HAL files a Rhino
    (a 120 mm tank killer) as a car and a Bobcat (an engineering vehicle) as
    heavy armor (RHQLibrary.sqf:279-309, then HAC_fnc2.sqf:2386-2390 by base
    class). Every question of "what is this vehicle" - armored threat, combat
    aircraft, air defence and its umbrella, the helicopter threat tier - is
    answered here from weapons, ammo and sensors, so modded factions work
    without class lists.
*/

ITW_CLASH_AirPictureEnabled = missionNamespace getVariable ["ITW_CLASH_AirPictureEnabled",true];
ITW_CLASH_AirPicturePoll = missionNamespace getVariable ["ITW_CLASH_AirPicturePoll",5];
// A sighting alone has to hold for this long before it is worth funding; a
// kill by enemy air is immediate (see the EntityKilled handler below).
ITW_CLASH_AirPictureSightingGrace = missionNamespace getVariable ["ITW_CLASH_AirPictureSightingGrace",15];
// Jets fly sortie loops, so a contact is kept for this long after it was last
// seen before the picture drops it.
ITW_CLASH_AirPictureUnseenTimeout = missionNamespace getVariable ["ITW_CLASH_AirPictureUnseenTimeout",300];
ITW_CLASH_AirPictureKnowledgeThreshold = missionNamespace getVariable ["ITW_CLASH_AirPictureKnowledgeThreshold",0.05];
/*
    Open question for Hark (the HAL front postdates the ETB design): HAL's
    dispatcher ignores threats outside a commander's front, which is what stops
    the Agios Dionysios loop. Aircraft cross a front in seconds, so by default
    the air picture does not apply it. Set this false to leash counter-air to
    the front like every ground threat.
*/
ITW_CLASH_AirPictureIgnoreFront = missionNamespace getVariable ["ITW_CLASH_AirPictureIgnoreFront",true];
// Four or more loaded air-to-air missiles is a fighter, not a CAS jet with a
// self-defence pair: only the former closes a helicopter corridor.
ITW_CLASH_AirPictureHardKillMissiles = missionNamespace getVariable ["ITW_CLASH_AirPictureHardKillMissiles",4];
ITW_CLASH_AirPictureManpadUmbrella = missionNamespace getVariable ["ITW_CLASH_AirPictureManpadUmbrella",3000];
ITW_CLASH_AirPictureStaticGunUmbrella = missionNamespace getVariable ["ITW_CLASH_AirPictureStaticGunUmbrella",1500];
ITW_CLASH_AirPictureRadarUmbrella = missionNamespace getVariable ["ITW_CLASH_AirPictureRadarUmbrella",5000];
ITW_CLASH_AirPictureSPAAUmbrella = missionNamespace getVariable ["ITW_CLASH_AirPictureSPAAUmbrella",3500];
ITW_CLASH_AirPictureCRAMUmbrella = missionNamespace getVariable ["ITW_CLASH_AirPictureCRAMUmbrella",3000];
// Hard-kill envelopes, for the corridor gate and the helicopter tiers.
ITW_CLASH_AirPictureGroundEnvelope = missionNamespace getVariable ["ITW_CLASH_AirPictureGroundEnvelope",4000];
// How close something of ours, or a known enemy, has to be to the destination
// before we call the place observed rather than unlooked-at. Generous on
// purpose: this decides whether a corridor is honestly UNKNOWN, and calling a
// place observed when it is not is how helicopters land into surprises.
ITW_CLASH_AirPictureObservedRadius = missionNamespace getVariable ["ITW_CLASH_AirPictureObservedRadius",800];
ITW_CLASH_AirPictureFighterEnvelope = missionNamespace getVariable ["ITW_CLASH_AirPictureFighterEnvelope",6000];
/*
    Two helicopters lost close together in a short window close that area,
    whatever shot them down: it catches a MANPADS nest and air defence nobody
    saw. The radius is deliberately wider than one launcher's reach - a single
    team can down two helicopters approaching from different directions, and
    their crash sites land well over a kilometre apart.
*/
ITW_CLASH_AirPictureLossRadius = missionNamespace getVariable ["ITW_CLASH_AirPictureLossRadius",2500];
ITW_CLASH_AirPictureLossWindow = missionNamespace getVariable ["ITW_CLASH_AirPictureLossWindow",600];
/*
    How many losses inside the radius and the window it takes to close an area.

    Was 2, and at a 2500m radius two was almost nothing: the run that prompted
    this raised 15 lift refusals and accepted none, 12 of them "recent-losses",
    while infantry walked 3484m, 3323m and 2200m on foot. Seven aircraft died
    across the map and their 2500m discs covered most of the operating area for
    the rest of the mission.

    The closure exists so a commander cannot feed the same AA nest on a
    timetable, and that remains worth having. Four losses in one place inside
    ten minutes is a nest. Two is a bad afternoon.
*/
ITW_CLASH_AirPictureLossThreshold = missionNamespace getVariable [
    "ITW_CLASH_AirPictureLossThreshold",4
];
ITW_CLASH_AirPictureLossClosure = missionNamespace getVariable ["ITW_CLASH_AirPictureLossClosure",600];
/*
    Ten minutes, flat. It does not scale.

    This used to double on every re-trip inside a 1800s window, to a 2400s cap,
    with each trip resetting the clock - so a repeatedly unlucky area was denied
    FORTY MINUTES from the most recent loss, which in a thirty minute run is
    permanent. Combined with a 2500m radius, that grounded every flight on the
    map for the rest of the mission. Hark: "this means that we potentially
    ground all flights the entire game because some shitbird IFV got lucky."

    The escalation was defending against a commander who learns the timetable
    and feeds the same nest on a schedule. That is a real failure mode, but it
    is now answered by WHAT does the killing rather than by how long the door
    stays shut - see fnc_LossWeight. An area that genuinely holds radar AA
    re-trips on its own merits every time an aircraft goes near it, so the
    closure does not need to grow to keep working.
*/
ITW_CLASH_AirPictureLossClosureMax = missionNamespace getVariable [
    "ITW_CLASH_AirPictureLossClosureMax",600
];

/*
    How long a hard-kill system keeps a corridor closed after it was last seen.

    These are measured in HAL CYCLES, not minutes, because the corridor reads
    HAL's own knowledge list and HAL refreshes that list exactly once per cycle.
    A cycle is (groups x 5) + ((10 + groups) / (0.5 + reflex)) x commDelay
    seconds (HAC_fnc2.sqf:1097) - about 2.2 minutes at 20 groups and 4.2 at 40 -
    and HAL publishes the figure as RydHQ_myDelay, which is what we read. A flat
    three-minute timer would be SHORTER than one cycle in a big game, so a
    corridor could reopen before HAL has had a chance to look again.

      Mobile hard-kill AA: three cycles, and never under the floor. Spotting
      flickers as units lose line of sight; under three cycles corridors blink
      open and shut, and much longer means one glimpse shuts a route for a
      quarter of an hour.

      A static SAM site: it cannot move, so "unseen" only means nobody is
      looking. It stays closed until the site is dead, with a safety valve so a
      site that died unseen cannot close a corridor forever.

      A fighter: its last known position is stale within a minute whatever we
      do, so the timer only stops a jet seen once from closing routes. The short
      window applies while the air picture scans faster than HAL's cycle, which
      is its whole purpose; if it is ever slowed past the cycle, one cycle is the
      floor instead.
*/
ITW_CLASH_AirPictureDenialMobileCycles = missionNamespace getVariable ["ITW_CLASH_AirPictureDenialMobileCycles",3];
ITW_CLASH_AirPictureDenialMobileFloor = missionNamespace getVariable ["ITW_CLASH_AirPictureDenialMobileFloor",480];
ITW_CLASH_AirPictureDenialStaticValve = missionNamespace getVariable ["ITW_CLASH_AirPictureDenialStaticValve",1200];
ITW_CLASH_AirPictureDenialFighterSeconds = missionNamespace getVariable ["ITW_CLASH_AirPictureDenialFighterSeconds",180];
// Fallback cycle length for a commander that has not published one yet.
ITW_CLASH_AirPictureDenialCycleFallback = missionNamespace getVariable ["ITW_CLASH_AirPictureDenialCycleFallback",130];

// Contacts per side: sideKey -> (contact key -> [aircraft,position,firstSeenAt,
// lastSeenAt,tier,immediate]).
ITW_CLASH_AirPictureContacts = createHashMap;
// Air losses: [position,time,class,weight,side] - the loss counter's raw
// material. The side is whose aircraft it was.
ITW_CLASH_AirPictureLosses = [];
// Areas the loss counter has closed: [position,trippedAt,closureSeconds,side].
// Closed for that side only.
ITW_CLASH_AirPictureLossAreas = [];
// Remembered hard-kill systems per side, so a corridor stays shut while HAL is
// merely not looking: sideKey -> (threat key -> entry).
ITW_CLASH_AirPictureDenials = createHashMap;

ITW_CLASH_AirPicture_fnc_Log = {
    params ["_event",["_payload",[]]];
    if (!isNil "ITW_CLASH_DualHAL_fnc_Log") then {
        ["air-picture-" + _event,_payload] call ITW_CLASH_DualHAL_fnc_Log;
    } else {
        diag_log format ["CLASH AIR PICTURE | %1 | %2",_event,_payload];
    };
    if (!isNil "ITW_CLASH_LoudDebug_fnc_Emit") then {
        ["air-picture",_event,_payload] call ITW_CLASH_LoudDebug_fnc_Emit;
    };
};

ITW_CLASH_AirPicture_fnc_SideKey = {
    params ["_side"];
    toUpperANSI str _side
};

// HAL's own anti-air designation: airLock above 1 means the round can engage
// air, which is how HAL auto-classifies AA vehicles (HAC_fnc2.sqf:2697).
ITW_CLASH_AirPicture_fnc_IsAntiAirAmmo = {
    params ["_ammo"];
    if (_ammo isEqualTo "") exitWith {false};
    (getNumber (configFile >> "CfgAmmo" >> _ammo >> "airLock")) > 1
};

// Gun or missile, from the round's own simulation, so a modded static works
// without a class list.
ITW_CLASH_AirPicture_fnc_AmmoIsGuided = {
    params ["_ammo"];
    if (_ammo isEqualTo "") exitWith {false};
    private _simulation = toLowerANSI getText (configFile >> "CfgAmmo" >> _ammo >> "simulation");
    _simulation in ["shotmissile","shotrocket","shotsubmunitions"]
};

// Anything that explodes rather than merely hitting: a door gunner's bullets
// are not ground attack, an unguided rocket pod is.
ITW_CLASH_AirPicture_fnc_AmmoIsOrdnance = {
    params ["_ammo"];
    if (_ammo isEqualTo "") exitWith {false};
    private _config = configFile >> "CfgAmmo" >> _ammo;
    private _simulation = toLowerANSI getText (_config >> "simulation");
    if (_simulation in ["shotmissile","shotrocket","shotbomb","shotsubmunitions"]) exitWith {true};
    (getNumber (_config >> "explosive")) > 0 && {(getNumber (_config >> "indirectHit")) > 5}
};

/*
    v6. Which kind of anti-armour a round is, for deciding who hunts tanks.

    Hark, 2026-11-02: "Being able to kill a tank shouldn't mean AT." A Bradley
    that meets a tank fights it, but only a tank gun or a dedicated carrier of a
    heavy anti-tank missile goes looking for one. Thresholds from the engine:
    tank rounds fly at 915-1700 m/s, the BMP-1's 73 mm at 350; missile
    penetrator calibre is TOW 60, Kornet 67, Javelin 65, Konkurs 50, Bastion 43,
    Malyutka 27; a heavy machine gun hits for about 30, a 25 mm round for 50.
*/
ITW_CLASH_AirPictureTankGunSpeed = missionNamespace getVariable ["ITW_CLASH_AirPictureTankGunSpeed",700];
ITW_CLASH_AirPictureHeavyMissilePenetration = missionNamespace getVariable ["ITW_CLASH_AirPictureHeavyMissilePenetration",50];
ITW_CLASH_AirPictureCannonHit = missionNamespace getVariable ["ITW_CLASH_AirPictureCannonHit",40];
ITW_CLASH_AirPicture_fnc_AmmoArmourRole = {
    params ["_ammo"];
    private _role = createHashMapFromArray [["tankGun",false],["heavyATMissile",false],["cannon",false]];
    if (_ammo isEqualTo "") exitWith {_role};
    private _config = configFile >> "CfgAmmo" >> _ammo;
    private _simulation = toLowerANSI getText (_config >> "simulation");
    // v7: a lobbed 40 mm grenade hits for 100 and is still not a cannon (the
    // ACV-P's Mk19 read as an IFV); the Checkbook's grenade speed, 185 m/s
    // grenades against the BMP-1's 350.
    if (
        _simulation in ["shotbullet","shotshell"]
        && {getNumber (_config >> "hit") > ITW_CLASH_AirPictureCannonHit}
        && {getNumber (_config >> "typicalSpeed") >= (missionNamespace getVariable ["ITW_CLASH_DualHALGrenadeSpeed",250])}
    ) then {
        _role set ["cannon",true];
    };
    if !([_ammo] call ITW_CLASH_DualHAL_fnc_IsAntiArmourAmmo) exitWith {_role};
    if (_simulation isEqualTo "shotshell" && {getNumber (_config >> "typicalSpeed") >= ITW_CLASH_AirPictureTankGunSpeed}) then {
        _role set ["tankGun",true];
    };
    if (_simulation isEqualTo "shotmissile") then {
        private _penetration = (getNumber (_config >> "caliber")) max
            (getNumber (configFile >> "CfgAmmo" >> getText (_config >> "submunitionAmmo") >> "caliber"));
        if (_penetration >= ITW_CLASH_AirPictureHeavyMissilePenetration) then {_role set ["heavyATMissile",true]};
    };
    _role
};

// Every magazine the vehicle really carries, turrets and pylons, as
// [magazine, turret path, rounds]. Same shape the echelon rule reads.
ITW_CLASH_AirPicture_fnc_Magazines = {
    params ["_veh"];
    if (isNull _veh) exitWith {[]};
    private _entries = ((magazinesAllTurrets _veh) apply {[_x#0,_x#1,_x#2]}) select {_x#0 != ""};
    {_entries pushBack [_x,"pylon",-1]} forEach ((getPylonMagazines _veh) - [""]);
    _entries
};

// What this vehicle can actually do, read off the vehicle: anti-armor from the
// engine's own ammo flag (the same test the echelon rule uses), anti-air from
// airLock, radar from the sensor components. Loaded rounds only, so a fighter
// that has shot its missiles drops a tier.
ITW_CLASH_AirPicture_fnc_WeaponProfile = {
    params ["_veh"];
    private _profile = createHashMapFromArray [
        ["antiArmor",false],["antiAir",false],["antiAirGun",false],
        ["antiAirMissile",false],["airToAirMissiles",0],["ordnance",false],
        ["armed",false],["radar",false],
        ["tankGun",false],["heavyATMissile",false],["cannon",false]
    ];
    if (isNull _veh) exitWith {_profile};

    {
        _x params ["_magazine","","_rounds"];
        private _ammo = getText (configFile >> "CfgMagazines" >> _magazine >> "ammo");
        if (_ammo isEqualTo "") then {continue};
        // A pylon reports -1 rounds; a turret magazine with none left is spent.
        if (_rounds == 0) then {continue};
        _profile set ["armed",true];
        if ([_ammo] call ITW_CLASH_DualHAL_fnc_IsAntiArmourAmmo) then {
            _profile set ["antiArmor",true];
        };
        private _role = [_ammo] call ITW_CLASH_AirPicture_fnc_AmmoArmourRole;
        {if (_role get _x) then {_profile set [_x,true]}} forEach ["tankGun","heavyATMissile","cannon"];
        if ([_ammo] call ITW_CLASH_AirPicture_fnc_AmmoIsOrdnance) then {
            _profile set ["ordnance",true];
        };
        if ([_ammo] call ITW_CLASH_AirPicture_fnc_IsAntiAirAmmo) then {
            _profile set ["antiAir",true];
            if ([_ammo] call ITW_CLASH_AirPicture_fnc_AmmoIsGuided) then {
                _profile set ["antiAirMissile",true];
                private _count = getNumber (configFile >> "CfgMagazines" >> _magazine >> "count");
                if (_rounds > 0) then {_count = _rounds};
                _profile set ["airToAirMissiles",(_profile get "airToAirMissiles") + (_count max 1)];
            } else {
                _profile set ["antiAirGun",true];
            };
        };
    } forEach ([_veh] call ITW_CLASH_AirPicture_fnc_Magazines);

    private _sensors = configFile >> "CfgVehicles" >> typeOf _veh >> "Components" >>
        "SensorsManagerComponent" >> "Components";
    if (isClass _sensors) then {
        private _radar = ("true" configClasses _sensors) findIf {
            private _kind = toLowerANSI getText (_x >> "class");
            _kind in ["activeradarsensorcomponent","passiveradarsensorcomponent"]
        };
        if (_radar >= 0) then {_profile set ["radar",true]};
    };
    _profile
};

/*
    The same questions, answered from a class's config instead of a spawned
    vehicle: what a candidate would be if it were bought. Every provider check
    is re-run on the real vehicle after it spawns, because a config guess can
    be wrong about pylons and loadouts - this only decides what is worth
    spawning. Cached: config reads are not free and the answer cannot change.
*/
ITW_CLASH_AirPictureClassProfiles = createHashMap;

ITW_CLASH_AirPicture_fnc_ConfigMagazines = {
    params ["_class"];
    private _cfg = configFile >> "CfgVehicles" >> _class;
    if !(isClass _cfg) exitWith {[]};
    private _magazines = getArray (_cfg >> "magazines");
    private _walk = {
        params ["_turrets"];
        {
            if (getNumber (_x >> "isPersonTurret") == 0) then {
                _magazines append getArray (_x >> "magazines");
            };
            [_x >> "Turrets"] call _walk;
        } forEach ("true" configClasses _turrets);
    };
    [_cfg >> "Turrets"] call _walk;
    // v5. What each pylon carries by default. Presets are only menu options,
    // and the first one is Empty on most modded jets.
    {
        _magazines pushBack getText (_x >> "attachment");
    } forEach ("true" configClasses (_cfg >> "Components" >> "TransportPylonsComponent" >> "Pylons"));
    _magazines = _magazines select {_x isEqualType "" && {_x isNotEqualTo ""}};
    _magazines arrayIntersect _magazines
};

ITW_CLASH_AirPicture_fnc_ClassProfile = {
    params ["_class"];
    private _cached = ITW_CLASH_AirPictureClassProfiles getOrDefault [_class,createHashMap];
    if (count _cached > 0) exitWith {_cached};

    private _profile = createHashMapFromArray [
        ["antiArmor",false],["antiAir",false],["antiAirGun",false],
        ["antiAirMissile",false],["airToAirMissiles",0],["ordnance",false],
        ["armed",false],["radar",false],
        ["tankGun",false],["heavyATMissile",false],["cannon",false]
    ];
    {
        private _ammo = getText (configFile >> "CfgMagazines" >> _x >> "ammo");
        if (_ammo isEqualTo "") then {continue};
        _profile set ["armed",true];
        if ([_ammo] call ITW_CLASH_DualHAL_fnc_IsAntiArmourAmmo) then {
            _profile set ["antiArmor",true];
        };
        private _role = [_ammo] call ITW_CLASH_AirPicture_fnc_AmmoArmourRole;
        {if (_role get _x) then {_profile set [_x,true]}} forEach ["tankGun","heavyATMissile","cannon"];
        if ([_ammo] call ITW_CLASH_AirPicture_fnc_AmmoIsOrdnance) then {
            _profile set ["ordnance",true];
        };
        if ([_ammo] call ITW_CLASH_AirPicture_fnc_IsAntiAirAmmo) then {
            _profile set ["antiAir",true];
            if ([_ammo] call ITW_CLASH_AirPicture_fnc_AmmoIsGuided) then {
                _profile set ["antiAirMissile",true];
                private _count = getNumber (configFile >> "CfgMagazines" >> _x >> "count");
                _profile set ["airToAirMissiles",(_profile get "airToAirMissiles") + (_count max 1)];
            } else {
                _profile set ["antiAirGun",true];
            };
        };
    } forEach ([_class] call ITW_CLASH_AirPicture_fnc_ConfigMagazines);

    private _sensors = configFile >> "CfgVehicles" >> _class >> "Components" >>
        "SensorsManagerComponent" >> "Components";
    if (isClass _sensors) then {
        private _radar = ("true" configClasses _sensors) findIf {
            (toLowerANSI getText (_x >> "class")) in
                ["activeradarsensorcomponent","passiveradarsensorcomponent"]
        };
        if (_radar >= 0) then {_profile set ["radar",true]};
    };
    ITW_CLASH_AirPictureClassProfiles set [_class,_profile];
    _profile
};

/*
    The anti-armor threat test, ours and not HAL's: an armored vehicle (tank or
    wheeled-APC base) carrying anti-armor weapons. HAL would miss every Rhino
    and count every Bobcat, so in the peer run its count would have been wrong
    in both directions (about 13 Rhinos and 8 Bobcats on the field).
*/
/*
    How much punishment a vehicle can take, as a grade: 0 soft, 1 protected,
    2 heavy.

    Read from the vehicle rather than a class list, like every other
    classification here. The kind answers first because it is what mods keep
    right - Tank covers the tracked armour family, Wheeled_APC_F the wheeled
    carriers - and the config armour value is the fallback for anything that
    inherits from neither.

    This exists because price is not suitability. Over a 70 minute run the ETB
    bought the same unarmoured AT buggy nine times to answer tanks, because
    candidates are sorted cheapest first and it was always the cheapest thing
    that carried an AT missile. Seven died, one of them 28 seconds after it was
    bought. Lethality was never the problem - an AT launcher kills a tank from
    any chassis - survival was.
*/
ITW_CLASH_AirPictureArmourHeavy = missionNamespace getVariable [
    "ITW_CLASH_AirPictureArmourHeavy",400
];
ITW_CLASH_AirPictureArmourLight = missionNamespace getVariable [
    "ITW_CLASH_AirPictureArmourLight",60
];
ITW_CLASH_AirPictureProtection = createHashMap;

ITW_CLASH_AirPicture_fnc_ProtectionGrade = {
    params ["_class"];
    if (_class isEqualTo "") exitWith {0};
    private _cached = ITW_CLASH_AirPictureProtection getOrDefault [_class,-1];
    if (_cached >= 0) exitWith {_cached};

    private _grade = 0;
    if (_class isKindOf "Tank") then {
        _grade = 2;
    } else {
        if (_class isKindOf "Wheeled_APC_F") then {
            _grade = 1;
        } else {
            private _armour = getNumber (configFile >> "CfgVehicles" >> _class >> "armor");
            if (_armour >= ITW_CLASH_AirPictureArmourHeavy) then {
                _grade = 2;
            } else {
                if (_armour >= ITW_CLASH_AirPictureArmourLight) then {_grade = 1};
            };
        };
    };
    ITW_CLASH_AirPictureProtection set [_class,_grade];
    _grade
};

/*
    The grade a counter needs to answer this threat. One below the threat's own
    is enough: an IFV may answer a tank, a soft vehicle may not. Demanding a
    match would price most factions out of answering armour at all.
*/
ITW_CLASH_AirPicture_fnc_RequiredGrade = {
    params ["_threatClass"];
    (([_threatClass] call ITW_CLASH_AirPicture_fnc_ProtectionGrade) - 1) max 0
};

ITW_CLASH_AirPicture_fnc_IsArmoredThreat = {
    params ["_veh"];
    if (isNull _veh || {!alive _veh}) exitWith {false};
    private _class = typeOf _veh;
    private _armored = _class isKindOf "Tank" || {_class isKindOf "Wheeled_APC_F"};
    if (!_armored) exitWith {false};
    ([_veh] call ITW_CLASH_AirPicture_fnc_WeaponProfile) get "antiArmor"
};

// A combat aircraft is one that can hurt something: ground-attack ordnance,
// anti-armor ammo or air-to-air missiles. A door-gun transport carries none of
// those and is not counter-air demand.
ITW_CLASH_AirPicture_fnc_IsCombatAircraft = {
    params ["_veh"];
    if (isNull _veh || {!alive _veh} || {!(_veh isKindOf "Air")}) exitWith {false};
    // Cached per airframe: this is asked of every enemy aircraft on the map
    // every 5 seconds, and whether a hull carries ordnance at all does not
    // change with its remaining rounds. The tier below is not cached, because
    // a fighter that has fired its missiles really has dropped a tier.
    private _cached = _veh getVariable ["ITW_CLASH_AirPictureCombat",-1];
    if (_cached >= 0) exitWith {_cached > 0};
    private _profile = [_veh] call ITW_CLASH_AirPicture_fnc_WeaponProfile;
    private _combat = (_profile get "antiArmor") || {_profile get "ordnance"} ||
        {_profile get "antiAirMissile"};
    _veh setVariable ["ITW_CLASH_AirPictureCombat",if (_combat) then {1} else {0}];
    _combat
};

// A fighter for coverage purposes: fixed-wing with air-to-air weapons.
ITW_CLASH_AirPicture_fnc_IsFighter = {
    params ["_veh"];
    if (isNull _veh || {!alive _veh} || {!(_veh isKindOf "Plane")}) exitWith {false};
    ([_veh] call ITW_CLASH_AirPicture_fnc_WeaponProfile) get "antiAirMissile"
};

/*
    SPAA: a ground vehicle whose weapons engage air and not armor. An IFV with
    an incidental AA ability does not qualify - it is an armor answer that
    happens to elevate, and HAL would send it forward.
*/
ITW_CLASH_AirPicture_fnc_IsSPAA = {
    params ["_veh"];
    if (isNull _veh || {!alive _veh} || {_veh isKindOf "Air"} || {_veh isKindOf "StaticWeapon"}) exitWith {false};
    private _profile = [_veh] call ITW_CLASH_AirPicture_fnc_WeaponProfile;
    (_profile get "antiAir") && {!(_profile get "antiArmor")}
};

/*
    Air defence, with the weight and umbrella it contributes to counter-air
    coverage. A static gun or launcher is one fixed, visible weapon, so it
    counts no more than a MANPAD squad; a radar SAM site genuinely denies
    airspace, so it counts like SPAA. Every one of them counts only for enemy
    aircraft inside its own umbrella - an AA squad on the far side of the map
    covers nothing, which is what made the earlier map-wide count wrong
    (commit 0689ac9).
*/
ITW_CLASH_AirPicture_fnc_AirDefenceProfile = {
    params ["_veh"];
    private _none = ["",0,0];
    if (isNull _veh || {!alive _veh}) exitWith {_none};
    private _profile = [_veh] call ITW_CLASH_AirPicture_fnc_WeaponProfile;
    if !(_profile get "antiAir") exitWith {_none};

    if (_veh getVariable ["ITW_CLASH_CRAM",false]) exitWith {
        ["CRAM",1,ITW_CLASH_AirPictureCRAMUmbrella]
    };
    if (_profile get "radar") exitWith {
        ["RADAR_SAM",1,ITW_CLASH_AirPictureRadarUmbrella]
    };
    if (_veh isKindOf "StaticWeapon") exitWith {
        if (_profile get "antiAirMissile") then {
            ["STATIC_AA_LAUNCHER",0.25,ITW_CLASH_AirPictureManpadUmbrella]
        } else {
            ["STATIC_AA_GUN",0.25,ITW_CLASH_AirPictureStaticGunUmbrella]
        }
    };
    if ([_veh] call ITW_CLASH_AirPicture_fnc_IsSPAA) exitWith {
        ["SPAA",1,ITW_CLASH_AirPictureSPAAUmbrella]
    };
    // A man carrying a launcher, or a vehicle that also kills armor: neither is
    // dedicated air defence.
    if (_veh isKindOf "CAManBase") exitWith {
        ["MANPAD",0.25,ITW_CLASH_AirPictureManpadUmbrella]
    };
    _none
};

/*
    Helicopter threat tier, classified from the vehicle like the armor fix.
    Most air defence changes HOW helicopters fly, not WHETHER they fly: only a
    system built to kill aircraft closes a corridor.
      TOLERATED: MANPADS, static AA guns, every helicopter, CAS jets and
                 gunships with a self-defence pair, unarmed aircraft. Never
                 blocks; near the landing zone it makes the LZ hot.
      HARD_KILL: dedicated AA vehicles, radar SAM sites, and FIXED-WING
                 aircraft with four or more loaded air-to-air missiles. Closes
                 the corridor.

    A helicopter is never hard kill, whatever it is carrying. An enemy gunship
    is a real and angry air threat - it opens counter-air demand like any other
    combat aircraft - but it is not the kind of thing that should shut a
    corridor down for ten minutes or until it dies. It is treated exactly like a
    CAS jet: fought, not routed around.
*/
ITW_CLASH_AirPicture_fnc_ThreatTier = {
    params ["_veh"];
    if (isNull _veh || {!alive _veh}) exitWith {["NONE",0]};
    private _profile = [_veh] call ITW_CLASH_AirPicture_fnc_WeaponProfile;

    if (_veh isKindOf "Air") exitWith {
        if (
            (_veh isKindOf "Plane")
            && {_profile get "antiAirMissile"}
            && {(_profile get "airToAirMissiles") >= ITW_CLASH_AirPictureHardKillMissiles}
        ) then {
            ["HARD_KILL",ITW_CLASH_AirPictureFighterEnvelope]
        } else {
            ["TOLERATED",0]
        }
    };
    if !(_profile get "antiAir") exitWith {["NONE",0]};
    if (_profile get "radar") exitWith {["HARD_KILL",ITW_CLASH_AirPictureRadarUmbrella]};
    if ([_veh] call ITW_CLASH_AirPicture_fnc_IsSPAA) exitWith {
        ["HARD_KILL",ITW_CLASH_AirPictureGroundEnvelope]
    };
    ["TOLERATED",0]
};

ITW_CLASH_AirPicture_fnc_ContactKey = {
    params ["_veh"];
    if (isNull _veh) exitWith {""};
    private _key = netId _veh;
    if (_key isEqualTo "" || {_key isEqualTo "0:0"}) then {_key = str _veh};
    _key
};

// Every unit whose knowledge counts for this commander: its own groups' units
// plus the HQ, exactly the set HAL's own known-enemy pass walks.
ITW_CLASH_AirPicture_fnc_Observers = {
    params ["_hq"];
    if (isNull _hq) exitWith {[]};
    private _side = side _hq;
    private _observers = [];
    {
        if (_x getVariable ["Ryd_NoReports",false]) then {continue};
        {
            if (alive _x) then {_observers pushBack _x};
        } forEach units _x;
    } forEach ((allGroups select {side _x == _side}) + [_hq]);
    _observers
};

ITW_CLASH_AirPicture_fnc_IsKnown = {
    params ["_veh","_observers"];
    if (isNull _veh) exitWith {false};
    (_observers findIf {
        (_x knowsAbout _veh) >= ITW_CLASH_AirPictureKnowledgeThreshold
    }) >= 0
};

// Enemy combat aircraft this commander can legitimately see, updated in place.
ITW_CLASH_AirPicture_fnc_Update = {
    params ["_hq"];
    if (isNull _hq) exitWith {false};
    private _side = side _hq;
    private _key = [_side] call ITW_CLASH_AirPicture_fnc_SideKey;
    private _contacts = ITW_CLASH_AirPictureContacts getOrDefault [_key,createHashMap,true];
    private _observers = [_hq] call ITW_CLASH_AirPicture_fnc_Observers;
    private _front = _hq getVariable ["RydHQ_Front",locationNull];
    private _applyFront = !ITW_CLASH_AirPictureIgnoreFront && {!isNull _front};

    private _seen = [];
    {
        private _veh = _x;
        if !([_veh] call ITW_CLASH_AirPicture_fnc_IsCombatAircraft) then {continue};
        if !([_veh,_observers] call ITW_CLASH_AirPicture_fnc_IsKnown) then {continue};
        private _position = getPosATL _veh;
        if (_applyFront && {!(_position in _front)}) then {continue};

        private _contactKey = [_veh] call ITW_CLASH_AirPicture_fnc_ContactKey;
        _seen pushBackUnique _contactKey;
        private _entry = _contacts getOrDefault [_contactKey,[]];
        ([_veh] call ITW_CLASH_AirPicture_fnc_ThreatTier) params ["_tier"];
        if (_entry isEqualTo []) then {
            _contacts set [_contactKey,[_veh,_position,time,time,_tier,false]];
            ["contact-opened",[
                _hq getVariable ["RydHQ_CodeSign","?"],typeOf _veh,
                _position apply {round _x},_tier
            ]] call ITW_CLASH_AirPicture_fnc_Log;
        } else {
            _entry set [1,_position];
            _entry set [3,time];
            _entry set [4,_tier];
        };
    } forEach (
        // Crewed aircraft only, and their crew's side, not the vehicle's
        // faction: an empty airframe on the apron is not a threat.
        vehicles select {
            _x isKindOf "Air" && {alive _x} && {
                private _commander = effectiveCommander _x;
                !isNull _commander && {alive _commander} && {
                    [side _commander,_side] call BIS_fnc_sideIsEnemy
                }
            }
        }
    );

    // Contacts are kept past the last sighting: jets fly sortie loops, and
    // dropping one the moment it turns away would reopen the demand every pass.
    {
        _y params ["_veh","","","_lastSeenAt"];
        if (
            isNull _veh
            || {!alive _veh}
            || {!(_x in _seen) && {(time - _lastSeenAt) > ITW_CLASH_AirPictureUnseenTimeout}}
        ) then {
            _contacts deleteAt _x;
            ["contact-closed",[
                _hq getVariable ["RydHQ_CodeSign","?"],
                if (isNull _veh) then {"<gone>"} else {typeOf _veh},
                round (time - _lastSeenAt)
            ]] call ITW_CLASH_AirPicture_fnc_Log;
        };
    } forEach (+_contacts);
    true
};

/*
    The signal, and the whole public contract: known hostile combat air for
    this commander, as [aircraft,position,firstSeenAt,lastSeenAt,tier,funded].
    "funded" is the only judgment in it - a sighting alone has to hold for the
    grace period, a kill by enemy air counts at once - and it is what lets
    ThreatCoverage fund the first air response with no wait.
*/
ITW_CLASH_AirPicture_fnc_Hostiles = {
    params ["_hq"];
    if (isNull _hq || {!ITW_CLASH_AirPictureEnabled}) exitWith {[]};
    private _key = [side _hq] call ITW_CLASH_AirPicture_fnc_SideKey;
    private _contacts = ITW_CLASH_AirPictureContacts getOrDefault [_key,createHashMap];
    private _result = [];
    {
        _y params ["_veh","_position","_firstSeenAt","_lastSeenAt","_tier","_immediate"];
        if (isNull _veh || {!alive _veh}) then {continue};
        private _funded = _immediate || {
            (time - _firstSeenAt) >= ITW_CLASH_AirPictureSightingGrace
        };
        _result pushBack [_veh,+_position,_firstSeenAt,_lastSeenAt,_tier,_funded];
    } forEach _contacts;
    _result
};

// HAL's own cycle length for this commander, as HAL itself computed it
// (HAC_fnc2.sqf:1099). Read rather than re-derived, so it tracks the
// commander's reflex and comms delay and survives an upstream formula change.
ITW_CLASH_AirPicture_fnc_HALCycleSeconds = {
    params ["_hq"];
    if (isNull _hq) exitWith {ITW_CLASH_AirPictureDenialCycleFallback};
    private _delay = _hq getVariable ["RydHQ_myDelay",0];
    if !(_delay isEqualType 0) exitWith {ITW_CLASH_AirPictureDenialCycleFallback};
    if (_delay <= 0) exitWith {ITW_CLASH_AirPictureDenialCycleFallback};
    _delay
};

// Which kind of denial this system is, because they expire on different rules.
// A site that cannot move is not the same evidence as a vehicle that can.
ITW_CLASH_AirPicture_fnc_DenialKind = {
    params ["_veh"];
    if (isNull _veh) exitWith {""};
    ([_veh] call ITW_CLASH_AirPicture_fnc_ThreatTier) params ["_tier"];
    if (_tier isNotEqualTo "HARD_KILL") exitWith {""};
    if (_veh isKindOf "Air") exitWith {"FIGHTER"};
    if (
        _veh isKindOf "StaticWeapon"
        || {([_veh] call ITW_CLASH_AirPicture_fnc_WeaponProfile) get "radar"}
    ) exitWith {"STATIC_SAM"};
    "MOBILE_AA"
};

// How long this kind of entry keeps its corridor shut once nobody can see it.
ITW_CLASH_AirPicture_fnc_DenialWindow = {
    params ["_hq","_kind"];
    private _cycle = [_hq] call ITW_CLASH_AirPicture_fnc_HALCycleSeconds;
    switch (_kind) do {
        case "MOBILE_AA": {
            (_cycle * ITW_CLASH_AirPictureDenialMobileCycles)
                max ITW_CLASH_AirPictureDenialMobileFloor
        };
        // The valve only; a live site is held by the alive test below instead.
        case "STATIC_SAM": {ITW_CLASH_AirPictureDenialStaticValve};
        case "FIGHTER": {
            if (ITW_CLASH_AirPicturePoll < _cycle) then {
                ITW_CLASH_AirPictureDenialFighterSeconds
            } else {
                _cycle
            }
        };
        default {_cycle};
    }
};

ITW_CLASH_AirPicture_fnc_Denials = {
    params ["_hq"];
    private _key = [side _hq] call ITW_CLASH_AirPicture_fnc_SideKey;
    private _denials = ITW_CLASH_AirPictureDenials getOrDefault [_key,createHashMap];
    if (count _denials == 0) then {ITW_CLASH_AirPictureDenials set [_key,_denials]};
    _denials
};

/*
    Record every hard-kill system this commander can currently see, and drop the
    ones whose evidence has gone stale. Called on the air picture's own clock, so
    the memory is refreshed far more often than HAL refreshes its knowledge.

    Seeing a threat again resets its timer, and a threat known dead reopens its
    corridor at once - a dead system is not evidence of anything.
*/
ITW_CLASH_AirPicture_fnc_RefreshDenials = {
    params ["_hq"];
    if (isNull _hq) exitWith {false};
    private _denials = [_hq] call ITW_CLASH_AirPicture_fnc_Denials;
    private _cycle = _hq getVariable ["RydHQ_Cyclecount",0];

    // Ground systems, from HAL's knowledge; aircraft, from our own contacts.
    private _seen = [];
    {
        private _veh = vehicle _x;
        if (isNull _veh || {!alive _veh}) then {continue};
        private _kind = [_veh] call ITW_CLASH_AirPicture_fnc_DenialKind;
        if (_kind isEqualTo "") then {continue};
        ([_veh] call ITW_CLASH_AirPicture_fnc_ThreatTier) params ["","_envelope"];
        private _threatKey = [_veh] call ITW_CLASH_AirPicture_fnc_ContactKey;
        _seen pushBackUnique _threatKey;
        private _entry = _denials getOrDefault [_threatKey,createHashMap];
        if (count _entry == 0) then {
            _denials set [_threatKey,createHashMapFromArray [
                ["vehicle",_veh],["kind",_kind],["position",getPosATL _veh],
                ["envelope",_envelope],["firstSeenAt",time],["lastSeenAt",time],
                ["lastSeenCycle",_cycle]
            ]];
            ["denial-opened",[
                _hq getVariable ["RydHQ_CodeSign","?"],_kind,typeOf _veh,
                (getPosATL _veh) apply {round _x},
                round ([_hq,_kind] call ITW_CLASH_AirPicture_fnc_DenialWindow)
            ]] call ITW_CLASH_AirPicture_fnc_Log;
        } else {
            _entry set ["position",getPosATL _veh];
            _entry set ["lastSeenAt",time];
            _entry set ["lastSeenCycle",_cycle];
            _entry set ["envelope",_envelope];
        };
    } forEach (
        (_hq getVariable ["RydHQ_KnEnemies",[]])
        + (([_hq] call ITW_CLASH_AirPicture_fnc_Hostiles) apply {_x#0})
    );

    {
        private _threatKey = _x;
        private _entry = _denials getOrDefault [_threatKey,createHashMap];
        if (count _entry == 0) then {continue};
        private _veh = _entry get "vehicle";
        private _kind = _entry get "kind";
        private _drop = "";

        // Known dead reopens at once, whatever the timer says.
        if (isNull _veh || {!alive _veh}) then {_drop = "dead"};

        if (_drop isEqualTo "" && {!(_threatKey in _seen)}) then {
            private _unseen = time - (_entry get "lastSeenAt");
            private _window = [_hq,_kind] call ITW_CLASH_AirPicture_fnc_DenialWindow;
            if (_kind isEqualTo "MOBILE_AA") then {
                // Three cycles AND the floor: whichever is longer.
                private _cycles = _cycle - (_entry get "lastSeenCycle");
                if (
                    _cycles >= ITW_CLASH_AirPictureDenialMobileCycles
                    && {_unseen >= _window}
                ) then {_drop = "unseen"};
            } else {
                if (_unseen >= _window) then {
                    _drop = if (_kind isEqualTo "STATIC_SAM") then {"safety-valve"} else {"unseen"};
                };
            };
        };

        if (_drop isNotEqualTo "") then {
            _denials deleteAt _threatKey;
            ["denial-closed",[
                _hq getVariable ["RydHQ_CodeSign","?"],_kind,
                if (isNull _veh) then {"<gone>"} else {typeOf _veh},
                _drop,round (time - (_entry get "lastSeenAt"))
            ]] call ITW_CLASH_AirPicture_fnc_Log;
        };
    } forEach (keys _denials);
    true
};

/*
    Enemy air defence that keeps a corridor shut, as [vehicle,kind,envelope].

    Remembered rather than merely live: HAL refreshes its knowledge once per
    cycle, so asking only "what does HAL know right now" reopened a route the
    moment a system fell out of the list - which is nearly always, since
    spotting flickers as units lose line of sight. The memory above decides
    when the evidence has actually gone stale.
*/
ITW_CLASH_AirPicture_fnc_KnownAirDefence = {
    params ["_hq"];
    if (isNull _hq) exitWith {[]};
    private _result = [];
    {
        private _veh = _y get "vehicle";
        if (isNull _veh || {!alive _veh}) then {continue};
        if (_veh isKindOf "Air") then {continue};
        _result pushBack [_veh,_y get "kind",_y get "envelope"];
    } forEach ([_hq] call ITW_CLASH_AirPicture_fnc_Denials);
    _result
};

/*
    An air loss, wherever it happened and whatever caused it.

    Each loss is checked against the recent ones: once
    ITW_CLASH_AirPictureLossThreshold of them fall inside the radius and the
    window, that area trips. A re-trip refreshes the closure; it does not
    lengthen it.

    Per side. The counter used to be one list for the whole map, so a BLUFOR
    helicopter downed by an OPFOR SAM closed that area to OPFOR's own lifts -
    the side whose air defence was working got grounded by its own success.
    A loss now counts only towards closing the area for the side that lost the
    aircraft, and only that side's corridors read the closure.
*/
/*
    Whose aircraft it was. A dead man reports civilian, so the side comes from
    the group he was still in when the kill event fired, and failing that from
    the airframe's config. sideUnknown when neither answers.
*/
ITW_CLASH_AirPicture_fnc_LossSide = {
    params [["_unit",objNull],["_veh",objNull]];
    private _side = if (isNull _unit) then {sideUnknown} else {side group _unit};
    if (_side in [west,east,independent]) exitWith {_side};
    if (isNull _veh) exitWith {sideUnknown};
    private _configSide = getNumber (configFile >> "CfgVehicles" >> typeOf _veh >> "side");
    [east,west,independent] param [_configSide,sideUnknown]
};
/*
    What a loss is worth, decided by what killed the aircraft.

    Hark: "losses due to AA, as in radar AA? yeah, different fucking story."

    An autocannon on an IFV that happened to be looking up, or a rifleman with
    a lucky burst, says nothing about whether the corridor is defended - it says
    a helicopter flew low over a vehicle. Closing a 2500m disc for ten minutes
    over that is how the whole map ended up grounded.

    Radar AA is the opposite: it is sited, it is deliberate, it covers an
    envelope rather than a point, and it will kill the next aircraft through
    just as reliably. So it counts double, and two of them close an area on
    their own.

    0  not an anti-air weapon at all - recorded for telemetry, never trips
    1  anti-air, unguided or no radar - MANPADs, AA guns
    2  radar-directed anti-air
*/
ITW_CLASH_AirPicture_fnc_LossWeight = {
    params [["_killer",objNull]];
    if (isNull _killer) exitWith {0};
    private _class = typeOf (vehicle _killer);
    if (_class isEqualTo "") exitWith {0};
    if (isNil "ITW_CLASH_AirPicture_fnc_ClassProfile") exitWith {1};

    private _profile = [_class] call ITW_CLASH_AirPicture_fnc_ClassProfile;
    if !(_profile get "antiAir") exitWith {0};
    if (_profile get "radar") exitWith {2};
    1
};

ITW_CLASH_AirPicture_fnc_RecordLoss = {
    params ["_veh",["_killer",objNull],["_side",sideUnknown]];
    if (isNull _veh) exitWith {false};
    private _position = getPosATL _veh;
    private _weight = [_killer] call ITW_CLASH_AirPicture_fnc_LossWeight;
    ITW_CLASH_AirPictureLosses pushBack [_position,time,typeOf _veh,_weight,_side];
    ITW_CLASH_AirPictureLosses = ITW_CLASH_AirPictureLosses select {
        (time - (_x#1)) <= (ITW_CLASH_AirPictureLossWindow + ITW_CLASH_AirPictureLossClosureMax)
    };
    ["air-loss",[
        typeOf _veh,_position apply {round _x},
        if (isNull _killer) then {"<unknown>"} else {typeOf (vehicle _killer)},
        _weight,
        toUpperANSI str _side
    ]] call ITW_CLASH_AirPicture_fnc_Log;

    // Enough AIR DEFENCE, close together in space and in time, to call it a
    // nest? Weighted, not counted: a lucky IFV contributes nothing and can
    // never close a corridor on its own, however many times it gets lucky.
    // Only this side's losses: the other side's dead aircraft say the area is
    // dangerous for THEM.
    private _nearby = ITW_CLASH_AirPictureLosses select {
        ((_x param [4,sideUnknown]) isEqualTo _side)
        && {((_x#0) distance2D _position) <= ITW_CLASH_AirPictureLossRadius}
        && {(time - (_x#1)) <= ITW_CLASH_AirPictureLossWindow}
    };
    private _score = 0;
    {_score = _score + (_x param [3,0])} forEach _nearby;
    if (_score < ITW_CLASH_AirPictureLossThreshold) exitWith {
        ["loss-below-threshold",[
            _score,ITW_CLASH_AirPictureLossThreshold,count _nearby,
            ITW_CLASH_AirPictureLossRadius,ITW_CLASH_AirPictureLossWindow,
            toUpperANSI str _side
        ]] call ITW_CLASH_AirPicture_fnc_Log;
        true
    };

    private _index = ITW_CLASH_AirPictureLossAreas findIf {
        ((_x param [3,sideUnknown]) isEqualTo _side)
        && {((_x#0) distance2D _position) <= ITW_CLASH_AirPictureLossRadius}
    };
    // Flat. A re-trip refreshes the ten minutes, it does not lengthen them.
    private _closure = ITW_CLASH_AirPictureLossClosure min
        ITW_CLASH_AirPictureLossClosureMax;
    if (_index >= 0) then {
        private _area = ITW_CLASH_AirPictureLossAreas#_index;
        _area set [0,_position];
        _area set [1,time];
        _area set [2,_closure];
    } else {
        ITW_CLASH_AirPictureLossAreas pushBack [_position,time,_closure,_side];
    };

    ["loss-area-closed",[
        _position apply {round _x},round _closure,count _nearby,
        if (_index >= 0) then {"escalated"} else {"first"},
        toUpperANSI str _side
    ]] call ITW_CLASH_AirPicture_fnc_Log;
    true
};

/*
    Loss counter: an area where this side lost enough aircraft to air defence,
    close together, stays shut to this side for its closure period. It catches
    a MANPADS nest the commander keeps feeding, and air defence nobody has seen.

    An area whose losses could not be attributed to a side (sideUnknown) closes
    for everyone, which is the old behaviour: with no way to tell whose air
    defence did it, refusing the route is the safe answer. A caller that passes
    no side gets every area, also the old behaviour.
*/
ITW_CLASH_AirPicture_fnc_LossClosed = {
    params ["_position",["_side",sideUnknown]];
    if (_position isEqualTo []) exitWith {false};
    // Forgotten the moment it reopens. There is no escalation memory to keep
    // any more: a nest that is still a nest re-trips on its own merits the next
    // time an aircraft goes near it.
    ITW_CLASH_AirPictureLossAreas = ITW_CLASH_AirPictureLossAreas select {
        (time - (_x#1)) <= (_x#2)
    };
    (ITW_CLASH_AirPictureLossAreas findIf {
        private _areaSide = _x param [3,sideUnknown];
        (
            (_side isEqualTo sideUnknown)
            || {_areaSide isEqualTo sideUnknown}
            || {_areaSide isEqualTo _side}
        )
        && {((_x#0) distance2D _position) <= ITW_CLASH_AirPictureLossRadius}
        && {(time - (_x#1)) <= (_x#2)}
    }) >= 0
};

/*
    The corridor from our air spawn to a threat, for the AA corridor gate.
    Thunder Run already classifies a corridor for a specific helicopter
    (ITW_CLASH_ThunderRun_Core.sqf:227-310) - that is the same question with
    countermeasures and a real airframe in it. This is the doctrine-level
    version: HAL's AA list holds lock-on SPAA such as Cheetah and Tigris
    (RHQLibrary.sqf:86, plus auto-classified lock-on AA), but not AA vehicles
    armed only with guns, and it knows nothing about where we have been losing
    helicopters. Both are added here.
      COLD:       CAS first - it arrives fastest.
      CONTESTED:  random among valid providers.
      HOT:        ground only.
      AIR_DENIED: ground only.
*/
/*
    Is anyone actually looking at this place?

    Three ways to have eyes on it, cheapest first: we know of an enemy near it
    (so something of ours saw one), we have a unit of our own close enough to
    see it, or it is ground we hold. None of those and we are flying blind,
    whatever the threat lists say.
*/
ITW_CLASH_AirPicture_fnc_Observed = {
    params ["_hq","_destination"];
    if (isNull _hq || {_destination isEqualTo []}) exitWith {false};
    private _radius = ITW_CLASH_AirPictureObservedRadius;

    // A known enemy near it means something of ours saw one.
    if ((_hq getVariable ["RydHQ_KnEnemies",[]]) findIf {
        !isNull _x && {alive _x}
        && {(getPosATL vehicle _x) distance2D _destination <= _radius}
    } >= 0) exitWith {true};

    // Or one of ours is close enough to be looking at it.
    private _seen = false;
    {
        if (isNull _x) then {continue};
        if ((units _x) findIf {
            alive _x && {(getPosATL vehicle _x) distance2D _destination <= _radius}
        } >= 0) exitWith {_seen = true};
    } forEach (_hq getVariable ["RydHQ_Friends",[]]);
    if (_seen) exitWith {true};

    // Or the recon UAV looked recently and found it empty. Only the UAV's
    // stamps count here: friendly presence is the test above, live, and
    // remembering it would quietly widen what reads as observed for every
    // corridor in the stack.
    !isNil "ITW_CLASH_Knowledge_fnc_LookedAt"
    && {[side _hq,_destination,-1,["uav"]] call ITW_CLASH_Knowledge_fnc_LookedAt}
};

/*
    Does this enemy aircraft close a route outright?

    HARD_KILL, the default, is the helicopter doctrine written on ThreatTier:
    only a fixed-wing aircraft carrying four or more air-to-air missiles closes
    a corridor. A CAS jet with a self-defence pair is TOLERATED - fought, not
    routed around. The corridor used to ask IsFighter here instead, which is
    true for any plane with any air-to-air missile, so every CAS jet with a pair
    closed every lift, hot drop and Thunder Run route within the fighter
    envelope for as long as it stayed in the picture. The hard-kill memory
    (DenialKind) already used the tier; this was the one place that did not.

    ANY_AA_MISSILE keeps the broader rule for the one caller asking a different
    question: whether to send a CAS aircraft at all (ThreatCoverage's provider
    choice), where a jet with a pair is still a real risk to ours.
*/
ITW_CLASH_AirPicture_fnc_DeniesAirspace = {
    params ["_veh",["_rule","HARD_KILL"]];
    if (isNull _veh || {!alive _veh} || {!(_veh isKindOf "Plane")}) exitWith {false};
    if (_rule isEqualTo "ANY_AA_MISSILE") exitWith {
        [_veh] call ITW_CLASH_AirPicture_fnc_IsFighter
    };
    (([_veh] call ITW_CLASH_AirPicture_fnc_ThreatTier) param [0,"NONE"]) isEqualTo "HARD_KILL"
};

ITW_CLASH_AirPicture_fnc_ClassifyCorridor = {
    params ["_hq","_origin","_destination",["_fighterRule","HARD_KILL"]];
    private _result = createHashMapFromArray [
        ["state","COLD"],["reason","corridor-clear"],
        ["aaDistance",1e12],["airDistance",1e12]
    ];
    if (
        isNull _hq || {_origin isEqualTo []} || {_destination isEqualTo []}
        || {isNil "ITW_CLASH_ThunderRun_fnc_CorridorStats"}
        || {isNil "RYD_PointToSecDst"}
    ) exitWith {
        _result set ["reason","corridor-unavailable"];
        _result
    };

    // HAL's own AA list, plus the gun-only AA vehicles it never files, plus
    // radar SAM sites: everything that is actually built to kill aircraft.
    private _groups = +(_hq getVariable ["RydHQ_AAthreat",[]]);
    {
        _x params ["_veh"];
        private _group = group effectiveCommander _veh;
        if (!isNull _group) then {_groups pushBackUnique _group};
    } forEach ([_hq] call ITW_CLASH_AirPicture_fnc_KnownAirDefence);

    private _aa = [_origin,_destination,_groups] call ITW_CLASH_ThunderRun_fnc_CorridorStats;
    _aa params ["_aaDistance","_aa1500","_aa1000"];
    _result set ["aaDistance",_aaDistance];

    // Enemy fighters on the route deny it outright. Which aircraft count as
    // fighters is the caller's rule: hard kill only for anything that flies
    // under the helicopter doctrine, any air-to-air missile for the CAS choice.
    private _airDistance = 1e12;
    {
        _x params ["_veh","_position"];
        if ([_veh,_fighterRule] call ITW_CLASH_AirPicture_fnc_DeniesAirspace) then {
            private _distance = [_origin,_destination,_position] call RYD_PointToSecDst;
            if (_distance >= 0 && {_distance < _airDistance}) then {_airDistance = _distance};
        };
    } forEach ([_hq] call ITW_CLASH_AirPicture_fnc_Hostiles);
    _result set ["airDistance",_airDistance];

    if (_airDistance < ITW_CLASH_AirPictureFighterEnvelope) exitWith {
        _result set ["state","AIR_DENIED"];
        _result set ["reason","enemy-fighter-corridor"];
        _result
    };
    if ([_destination,side _hq] call ITW_CLASH_AirPicture_fnc_LossClosed) exitWith {
        _result set ["state","AIR_DENIED"];
        _result set ["reason","recent-losses"];
        _result
    };
    if (_aa1000 >= 3 || {_aa1500 >= 4}) exitWith {
        _result set ["state","AIR_DENIED"];
        _result set ["reason","aa-concentration"];
        _result
    };
    if (_aaDistance < 1500) exitWith {
        _result set ["state","HOT"];
        _result set ["reason","aa-hot-corridor"];
        _result
    };
    if (_aaDistance < ITW_CLASH_AirPictureGroundEnvelope) exitWith {
        _result set ["state","CONTESTED"];
        _result set ["reason","aa-contested-corridor"];
        _result
    };

    /*
        Clear and unlooked-at are not the same answer.

        Every test above is a function of what this commander KNOWS. A corridor
        nobody has observed fails all of them and used to come back
        COLD/corridor-clear - the same verdict as a corridor verified empty. So
        HotDrop declined it, HAL flew an ordinary landing approach, and the
        helicopter found out what was there by being shot at. That is where the
        Littlebirds were going.

        UNKNOWN is the honest answer when we have neither seen a threat near
        the destination nor anyone looking at it. It is deliberately NOT a
        denial: callers that only care about measured threat can treat it as
        COLD, while callers with something to lose - an airframe full of
        infantry - can insist on a profile that survives being wrong.
    */
    if ([_hq,_destination] call ITW_CLASH_AirPicture_fnc_Observed) exitWith {_result};
    _result set ["state","UNKNOWN"];
    _result set ["reason","destination-unobserved"];
    _result
};

/*
    The kill trigger. A commander should not have to wait out the sighting
    grace period after an enemy aircraft has already killed something of ours:
    that contact is funded the moment it happens, and the loss is recorded for
    the corridor's loss counter whatever killed it.
*/
ITW_CLASH_AirPicture_fnc_OnKill = {
    params [["_killed",objNull],["_killer",objNull]];
    if (isNull _killed) exitWith {false};
    private _victim = vehicle _killed;
    if (_victim isKindOf "Air" && {_killed isEqualTo effectiveCommander _victim}) then {
        private _lostSide = [_killed,_victim] call ITW_CLASH_AirPicture_fnc_LossSide;
        [_victim,_killer,_lostSide] call ITW_CLASH_AirPicture_fnc_RecordLoss;
    };
    if (isNull _killer) exitWith {false};
    private _shooter = vehicle _killer;
    if !([_shooter] call ITW_CLASH_AirPicture_fnc_IsCombatAircraft) exitWith {false};
    private _shooterCommander = effectiveCommander _shooter;
    if (isNull _shooterCommander) then {_shooterCommander = _killer};
    if !([side _shooterCommander,side _killed] call BIS_fnc_sideIsEnemy) exitWith {false};

    private _key = [side _killed] call ITW_CLASH_AirPicture_fnc_SideKey;
    private _contacts = ITW_CLASH_AirPictureContacts getOrDefault [_key,createHashMap,true];
    private _contactKey = [_shooter] call ITW_CLASH_AirPicture_fnc_ContactKey;
    private _entry = _contacts getOrDefault [_contactKey,[]];
    ([_shooter] call ITW_CLASH_AirPicture_fnc_ThreatTier) params ["_tier"];
    if (_entry isEqualTo []) then {
        _contacts set [_contactKey,[_shooter,getPosATL _shooter,time,time,_tier,true]];
    } else {
        _entry set [1,getPosATL _shooter];
        _entry set [3,time];
        _entry set [5,true];
    };
    ["kill-trigger",[
        toUpperANSI str (side _killed),typeOf _shooter,typeOf _victim,
        (getPosATL _shooter) apply {round _x}
    ]] call ITW_CLASH_AirPicture_fnc_Log;
    true
};

addMissionEventHandler ["EntityKilled",{
    params [["_killed",objNull],["_killer",objNull]];
    if (ITW_CLASH_AirPictureEnabled) then {
        [_killed,_killer] call ITW_CLASH_AirPicture_fnc_OnKill;
    };
}];

[] spawn {
    scriptName "ITW_CLASH_AirPicture";
    waitUntil {
        sleep 1;
        !isNil "ITW_CLASH_fnc_GetCommanderForSide" || {
            missionNamespace getVariable ["ITW_GameOver",false]
        }
    };

    while {isNil "ITW_GameOver" || {!ITW_GameOver}} do {
        if (ITW_CLASH_AirPictureEnabled) then {
            private _sides = [];
            if (!isNil "ITW_PlayerSide") then {_sides pushBackUnique ITW_PlayerSide};
            if (!isNil "ITW_EnemySide") then {_sides pushBackUnique ITW_EnemySide};
            {
                private _hq = [_x] call ITW_CLASH_fnc_GetCommanderForSide;
                if (!isNull _hq) then {
                    [_hq] call ITW_CLASH_AirPicture_fnc_Update;
                    // The denial memory is refreshed on this clock, not HAL's:
                    // that is the whole point of keeping it.
                    [_hq] call ITW_CLASH_AirPicture_fnc_RefreshDenials;
                };
            } forEach _sides;
        };
        sleep ITW_CLASH_AirPicturePoll;
    };
};

ITW_CLASH_AirPictureReady = true;
diag_log format [
    "CLASH BOOT | air-picture-ready | version=%1 poll=%2 grace=%3 unseen=%4 knowledge=%5 ignoreFront=%6 denialCycles=%7 denialFloor=%8 staticValve=%9 fighterWindow=%10 lossRadius=%11 lossClosure=%12-%13 observeOnly=true halCycleUntouched=true classification=vehicle denialTimersInHALCycles=true lossClosuresPerSide=true corridorFighterRule=HARD_KILL casFighterRule=ANY_AA_MISSILE",
    ITW_CLASH_AirPictureVersion,
    ITW_CLASH_AirPicturePoll,
    ITW_CLASH_AirPictureSightingGrace,
    ITW_CLASH_AirPictureUnseenTimeout,
    ITW_CLASH_AirPictureKnowledgeThreshold,
    ITW_CLASH_AirPictureIgnoreFront,
    ITW_CLASH_AirPictureDenialMobileCycles,
    ITW_CLASH_AirPictureDenialMobileFloor,
    ITW_CLASH_AirPictureDenialStaticValve,
    ITW_CLASH_AirPictureDenialFighterSeconds,
    ITW_CLASH_AirPictureLossRadius,
    ITW_CLASH_AirPictureLossClosure,
    ITW_CLASH_AirPictureLossClosureMax
];
true
