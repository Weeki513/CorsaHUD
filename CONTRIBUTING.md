# Building and testing CorsaHUD

Use a clean checkout. The game and a driver's recordings are optional for the tests below. Builds are local and never install anything into a running simulator.

## Versioning

[Version policy](docs/versioning.md) · The source of truth is the VERSION entry in `src/CorsaHUD/manifest.ini`. The HUD, installer, report viewer and bundle names use the same value. The public line starts at 0.1.0. Select the current GitHub release via Latest, since legacy 2.x and 3.x test tags remain in the archive.

Use a local testing branch for private builds. Start a target once, then increment the build on each iteration. Only a reviewed aggregate goes to main. Keep private commits, local tags, telemetry and user settings out of the public history. Use a squash when bringing the reviewed result to main. A public version must be one patch, minor or explicitly chosen major step beyond the previous public release.

```sh
python tools/versioning.py show
python tools/versioning.py patch --dry-run
python tools/versioning.py patch       # begin the next patch at beta.1.1
python tools/versioning.py build       # beta.1.2
python tools/versioning.py cycle       # beta.2.1
python tools/versioning.py rc          # rc.1.1
python tools/versioning.py finalize    # remove the testing suffix
```

Use `minor --stage alpha` for an experimental new feature, then `beta` to advance the stage. The commands only change the source manifest. They never install, commit, create tags or publish. Record one summary per public version at the top of CHANGELOG.md. Avoid publishing a release for a documentation-only change.

## Test

The reference test environment uses Python 3.12, Lupa 2.9 with Lua 5.1 and Node.js. The offline installer uses the Python standard library only.

```sh
python3 -m venv .venv
source .venv/bin/activate
python -m pip install lupa==2.9
python tests/versioning_check.py
python tests/run.py --samples dist/samples
python tests/capture_check.py
python tests/studio_check.py
python tests/field_check.py
python tests/menu_cells.py
python tests/library_check.py
node tests/analysis.js dist/samples
node tests/gmeter.js
```

`tests/garage.lua` provides a few model profiles for an isolated checkout. The installer builds the player's actual profile list locally. Optional recorded laps can be supplied explicitly with `--audit`. Do not commit captures or builds. Test outcomes should identify synthetic checks, telemetry replay and live drives separately.

## Build the public package

The reference compiler is MinGW-w64 GCC 13.2.0. Make sure `x86_64-w64-mingw32-gcc` is on your PATH. The build compiles the optional pit helper from `tools/pit_arrows.c`. There is no prebuilt executable in Git.

```sh
python tools/build_public.py
cd dist
shasum -a 256 -c SHA256SUMS.txt
cd ..
```

The output is a macOS/CrossOver ZIP and a checksum file. On macOS, test the Finder scripts in an isolated directory after generating the samples above.

```sh
python tests/package.py --zip dist/CorsaHUD-*-macOS.zip --samples dist/samples
```

For a local preview of the HUD, run `python tools/preview.py` with Chrome installed, optionally passing `--browser /path/to/chromium`. This renders a synthetic Lua fixture. To build just the local viewer, run `python tools/build_view.py` and open `analysis/CorsaHUD-Laps.html`.

## Code map

| Path | Responsibility |
|---|---|
| `src/CorsaHUD/CorsaHUD.lua` | CSP callbacks, overlay and settings entry points |
| `ch_state.lua`, `ch_vehicle.lua`, `ch_laps.lua` | Session state, normalized telemetry and timing |
| `ch_circuit.lua`, `ch_corner.lua`, `ch_corner_store.lua`, `ch_trainer.lua` | Turn boundaries, comparison, bounded local history and notification policy |
| `ch_ghost.lua`, `ch_trail.lua` | Reference lap recording and practice ghost |
| `ch_engineer.lua`, `ch_strategy.lua`, `ch_order.lua` | Planning, user approval, pit-menu verification and service checks |
| `tools/manager.py`, `tools/garage.py` | Installation, rollback and per-installation profile generation |
| `ch_field.lua`, `ch_retention.lua` | Offline field sampling and the 48-hour retention worker |
| `tools/studio_export.py`, `tools/studio_storage.py`, `tools/studio_records.py` | Session-only text ZIPs, storage and playable record preservation |
| `src/CorsaHUD/ch_review.lua` | Size-limited secondary recording for long stints and pit decisions |
| `studio/` | Offline session browser, synchronized traces, strategy, coaching and setup views |
| `tools/studio.py`, `tools/studio_data.py` | Import, validate, reconcile and archive measurements in standalone HTML |
| `analysis/` | Compact lap viewer |
| `tests/` | Synthetic fixtures, regression suites and optional replay adapters |

Vehicle size tables contain compact numeric approximations used by the radar and schematic. The developer tools can regenerate measurements from locally installed models. No car models, skins, game binaries, private garage inventory or personal laps are required in the repository.

The Studio test drives the Lua recorder with synthetic input, adds synthetic order receipts, checks the main and fallback data, then tests archive reuse and invalid files. The generated `CorsaHUD-Studio.html` contains private telemetry. Only the viewer templates belong in source control. Keep the embedded JSON escaped, build a clean package and exercise a new report with no network access.

## Changes

For a gameplay change, add a deterministic fixture, run the relevant tests, and update the guide if the interaction changes. Keep user approval and focus checks on offline pit input. A turn notification must never change which observations are recorded. When reporting a problem, describe the version, session type and steps to reproduce it. Remove personal paths and identifiers from any excerpts you choose to share.
