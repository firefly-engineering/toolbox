# lean-toolchain

## Overview

Lean toolchain (the Lean compiler, the elan version manager and, depending on the version, mathlib) assembled with `toolboxLib.buildToolchain`.

## Interface

- Registry entry `toolbox.lean-toolchain` (stamp `kind = "toolchain"`, `components` per version). Versions, default and component pins: see `data.json`.
- `default.nix`: `toolboxLib.buildToolchain { inherit toolbox pkgs; name = "lean-toolchain"; dataPath = ./data.json; }`; no custom Nix logic.
- Components: [lean](../lean/EGM.md), [elan](../elan/EGM.md) and, depending on the version, [mathlib](../mathlib/EGM.md).

## Invariants

- Every component key is a toolbox package name and every pin is a version key in that package's `data.json`; `nix flake check` fails otherwise.
- `elan` installs no `lean`/`lake` proxies, so the pinned `lean` is the one on `PATH`.
- A mathlib build records the Lean it was compiled with (its own `lean` pin); nothing checks that this matches the toolchain's `lean` component.
- Versions are integer strings; a new composition is a new version key, existing ones are never edited.
- Available systems are the intersection of the components' `meta.platforms`.

## Side Effects

- None of its own: builds only a symlink farm over the component derivations.

## Verification

Run from the repository root:

```bash
nix build --no-link .#lean-toolchain.default
printf '%s' "$PWD" > .devenv-root
nix flake check --impure --override-input devenv-root "file+file://$PWD/.devenv-root"
```
