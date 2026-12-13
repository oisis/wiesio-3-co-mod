# Native side: game exe, WitcherNativeBridge, ASI loading

Findings from Phase 1 analysis (2026-12-13). Status per claim: **VERIFIED** (seen in code, bytes or docs),
**UNKNOWN** (needs a run in game). Re-check with `tools/re/exe_check.py` after every game patch.

## Target build

| Field | Value | Status |
|---|---|---|
| Executable | `bin/x64_dx12/witcher3.exe` (Remastered ships no `bin/x64`) | VERIFIED |
| FileVersion | `5.0.17.31492` | VERIFIED (`exe_check.py`) |
| PE TimeDateStamp | `0x6b070671` | VERIFIED |
| Steam buildid | `26940956` (app 292030) | VERIFIED (appmanifest) |
| File date | 2026-12-11 | VERIFIED |

The plugin refuses to run on any other PE timestamp (same approach as the owner's nightreign-pvp mod): it logs why and stays inert.

## Script ↔ native: WitcherNativeBridge (WNB)

Repo: <https://github.com/rejuvenate7/WitcherNativeBridge>, MIT. Releases: `v2.0.0-remastered` (2026-10-07),
`v1.0.0-4.04`. Last commit `9c97ddf` "update for 5.01c" (2026-10-29), newer than the latest release.

### API (VERIFIED, `include/WitcherNativeBridgeApi.h`, API version 2)

```c
uint32_t WNB_GetApiVersion(void);                               /* == 2 */
bool     WNB_RegisterNative(const char *name, void (*impl)(void *ctx, void *frame, void *result));
int      WNB_ReadIntParameter(void *frame);
bool     WNB_ReadBoolParameter(void *frame);
float    WNB_ReadFloatParameter(void *frame);
WNB_Name WNB_ReadNameParameter(void *frame);
int      WNB_ReadStringParameter(void *frame, WNB_String *text);
void     WNB_ReturnVoid(void *frame);
void     WNB_ReturnInt(void *frame, void *result, int value);
void     WNB_ReturnBool(void *frame, void *result, bool value);
void     WNB_ReturnFloat(void *frame, void *result, float value);
bool     WNB_ReturnString(void *frame, void *result, const wchar_t *value, uint32_t length);
void     WNB_ReturnName(void *frame, void *result, WNB_Name value);
void     WNB_ReturnNameFromString(void *frame, void *result, const wchar_t *value);
```

- Script side: `import function W3C_Ping(v : int) : int;`. The name must match the registered name.
- VERIFIED in game (2026-12-13, T7): int param/return, two float params + float return (`1.5 + 0.25*7 -> 3.25`),
  `WNB_ReturnVoid` for a script function without a return type, `WNB_ReadNameParameter` (a process-local
  name index, e.g. 9689 for `'Exploration'`) and `WNB_ReturnNameFromString(L"W3CSpikeOk")` compared equal to
  `'W3CSpikeOk'` in script. `WNB_Name` is `int32_t`. Name indices are local to one process: never send them over
  the network, send ints.
- Parameters must be read in declaration order, then exactly one `WNB_Return*` call.
- The shipped header is C++ only (`inline constexpr`, `<cstdint>`). We keep our own C header (`client/wnb.h`).
- A VS build produces `WitcherNativeBridge.asi` + an MSVC import `.lib` (DLL name `WitcherNativeBridge.asi`).

### Where the `.asi` comes from (VERIFIED 2026-12-13, GitHub API)

- The GitHub releases carry **no binary**: `v2.0.0-remastered` has only `Remastered.zip` (2236 B,
  sha256 `6386aa6e…`), `v1.0.0-4.04` only `4.04.zip` (2236 B). The repo has no prebuilt `.asi` and no CI.
  WitcherOnline publishes no GitHub releases either.
- M1 source (owner decision 2026-12-13): the separate Nexus mod 13743
  <https://www.nexusmods.com/witcher3/mods/13743>, file "Witcher Native Bridge API - Remastered" (named in the
  WitcherOnline client setup guide), downloaded by hand into `vendor/`. `tools/third_party.txt` pins its sha256
  without a URL; `tools/install.sh` only verifies it. Which WNB commit that build comes from is UNKNOWN.
- The WitcherOnline package (Nexus 11590, 5.02) does **not** contain the bridge: it ships only
  `bin/x64_dx12/WitcherOnlineClient.asi`, which imports `WNB_*` from `WitcherNativeBridge.asi` (`objdump -p`). VERIFIED.
- Planned source, once the project has a GitHub repo: build WNB `master` with MSVC in GitHub Actions
  (`windows-latest`) and pin that artifact.

### WNB 2.0.2 needs VC++ runtime >= 14.40 (VERIFIED 2026-12-13, T4)

- Observed (V-local): with Ultimate ASI Loader + `WitcherNativeBridge.asi` 2.0.2 the game process exits ~2 s after
  start, no crash report, no `WitcherNativeBridge.log`. Same with our plugin removed (WNB alone). Loader + our plugin
  without WNB runs fine (T2). Our plugin logs `exe ok` and never returns from `LoadLibraryA("WitcherNativeBridge.asi")`.
- Cause (VERIFIED: fixed by updating the runtime, nothing else changed): WNB 2.0.2 is linked with MSVC 14.40 (VS 2022 17.10, `MinorLinkerVersion 40`) and
  imports `_Mtx_lock`/`_Mtx_unlock` (`std::mutex`). The Proton prefix has `msvcp140.dll` 14.28.29334. Binaries
  built with VS 17.10+ crash in `std::mutex::lock` on a runtime older than 14.40 (constexpr `mutex` constructor
  change in the MSVC STL).
- Fix options, cheapest first: (1) VC++ 2015–2022 runtime >= 14.40 in the prefix (`protontricks 292030 vcrun2022`),
  and document it as a player requirement; (2) build WNB master ourselves with
  `_DISABLE_CONSTEXPR_MUTEX_CONSTRUCTOR` (works on any 14.x runtime); (3) own C reimplementation (see Strings).
- Applied (1) on the dev prefix: `msvcp140.dll` 14.44.35211. Under protontricks the VC redist installer needs a
  display: run it from the desktop session, or set `DISPLAY` and `XAUTHORITY` (else `Failed to create window`,
  exit 0x582, `dd_vcredist_*.log` in the prefix `Temp`). Player requirement: VC++ 2015–2022 x64 >= 14.40.
- Result on our build (V-local): WNB logs `registration sites=279 consensus=279`, `string marshalling resolution OK`,
  `native registration: W3C_Ping=OK`; our plugin logs `bridge ok api 2`; script call `W3C_Ping(41)` returns 42.
  Registering from the plugin's worker thread right after load is early enough.
- Without the bridge (VERIFIED 2026-12-13): our plugin logs `bridge failed: not loaded` and stays up; the game
  disables our script mod because the `import function` does not resolve (runtime-and-platforms.md, question 15).
  So a missing or broken bridge never crashes the game, but it switches the mod off persistently.

### How it finds the engine (VERIFIED, `src/NativeBridge.cpp:74-80, 590-660`)

- Pattern scan, no hardcoded addresses. Needs >= 32 matches of the "registration" pattern, all resolving to the
  same 7 call targets (alloc, memset, name pool, add name, function ctor, script system, `registerGlobal`).
- Inline-hooks `registerGlobal` after checking a fixed 15-byte prologue.
- On our build: 279 matches, all targets consistent, prologue matches → registration should work.

### Strings (VERIFIED statically, UNKNOWN at runtime)

- String marshalling uses a second pattern. Our exe: 5.01c pattern = 70 matches, old pattern = 0.
- A WNB build from before `9c97ddf` lacks the 5.01c fix → string params/returns probably broken. Whether the
  Nexus build has the fix is UNKNOWN, so we treat strings as broken.
  int/float/bool/name do not depend on that pattern (opcode table found separately, `NativeBridge.cpp:193-206`).
- Options, cheapest first: (1) avoid strings, since the protocol is binary anyway; (2) build WNB master with MSVC
  in GitHub Actions (`windows-latest`), no RE needed; (3) reimplement WNB in C with vectored exception handling.

### Registration timing (VERIFIED, `NativeBridge.cpp:526-533, 712-735`)

Registrations are queued and flushed only inside the hooked `registerGlobal`, i.e. while the engine registers
its own natives at startup. A native registered later is never flushed. Our plugin must call
`WNB_RegisterNative` from its init thread immediately after load.

### Using WNB from a zig/MinGW plugin

- Building WNB itself with zig/MinGW: **REFUTED**: it uses MSVC SEH `__try/__except` (`NativeBridge.cpp:362, 408, 477, 751+`).
- Runtime binding: `LoadLibraryA("WitcherNativeBridge.asi")` + `GetProcAddress`. This is the chosen approach. Win64 has one
  calling convention, so callback types line up.
- Linking the MSVC `.lib` with zig's lld: UNKNOWN, not needed.

## ASI loading

- Ultimate ASI Loader (<https://github.com/ThirteenAG/Ultimate-ASI-Loader>) as `bin/x64_dx12/dinput8.dll`
  (alternatives: `winmm.dll`, `version.dll`). Loads `.asi` from the exe dir, `scripts/`, `plugins/`, `update/`. VERIFIED (docs).
- WitcherOnline on Remastered ships exactly that: `WitcherOnlineClient.asi` + `dinput8.dll` in `bin/x64_dx12`. VERIFIED.
- Under Proton the DLL needs a `dinput8=n,b` override. Launch details: `docs/re/runtime-and-platforms.md`.

## WitcherScript has no network API (VERIFIED)

Grep over 1524 vanilla `.ws`: 573 global `import function`, 355 `import class`, 2703 imported class methods;
no socket/udp/tcp/http. Only Galaxy and telemetry imports (`r4guimanager.ws:230-239`). All networking goes
through our plugin. Script API map: `docs/re/witcherscript-api.md`.

## Reference: WitcherOnline (GPL-3.0: ideas only, no code copied, we are MIT)

- Repo <https://github.com/rejuvenate7/WitcherOnline>. Remastered support since `3990822` (2026-11-01).
  Since `b46c3eb` (2026-12-03) scripts ship only as `precompiled.rsblob`; readable `.ws` at `b46c3eb^`.
- Natives: `WO_Send`, `WO_Poll`, `WO_Tick`, `WO_Str`, `WO_NameAt`, queues between script and network thread.
- Protocol: tab-separated text `opcode\tplayerId\tusername\tfields…`, Java UDP server, port 40000, 100 ms broadcast.

## Exe-level RE: not needed yet

Nothing on the roadmap through the first vertical slice needs Ghidra: WNB covers native registration and the
script API covers game state. Ghidra is installed on the dev machine. Do exe RE only when a concrete need
appears (string marshalling reimplementation, a native that scripts cannot reach), and record it here.
