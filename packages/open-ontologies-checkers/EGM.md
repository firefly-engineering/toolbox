# open-ontologies-checkers

## Overview

Packages open-ontologies' Lean proof checkers (`oo-cert`, `oo-horn`, `oo-shacl`, `oo-folmodel` and others), built from the Lean project under `lean/` in the upstream source. The engine's certified paths run them from `$PATH`, and an auditor can re-check an archived certificate with them alone. Upstream releases only a subset, for x86_64-linux. It has no `data.json` of its own.

## Interface

- Registry entry `toolbox.open-ontologies-checkers` (stamp `kind = "package"`). Versions and default: those of [open-ontologies](../open-ontologies/EGM.md); see `packages/open-ontologies/data.json`.
- Builder: a custom `stdenv.mkDerivation` running `lake build` in `lean/`.
- Installs into `bin/` every file in `.lake/build/bin` whose name has no dot (Lake's `.hash`, `.rsp` and `.trace` records are left out).
- Cross-package dependency: `toolbox.lean.versions.${versionData.lean}` (see [lean](../lean/EGM.md)).

## Invariants

- The source pin (`owner`, `repo`, `rev`, `sha256`) comes from `packages/open-ontologies/data.json`, so the checkers never verify a different version's certificate format.
- `lean` in that file must be the toolbox Lean matching upstream's `lean/lean-toolchain` at `rev`: nothing checks this.

## Side Effects

- Build time only: fixed-output source fetch and the Lean build.

## Verification

Run from the repository root:

```bash
nix build --no-link .#open-ontologies-checkers.default
printf '%s' "$PWD" > .devenv-root
nix flake check --impure --override-input devenv-root "file+file://$PWD/.devenv-root"
```
