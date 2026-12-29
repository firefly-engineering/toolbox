# blood-toolchain

## Overview

Blood toolchain (the `blood` compiler and its agent skill) assembled with `toolboxLib.buildToolchain`.

## Interface

- Registry entry `toolbox.blood-toolchain` (stamp `kind = "toolchain"`, `components` per version). Versions, default and component pins: see `data.json`.
- `default.nix`: `toolboxLib.buildToolchain { inherit toolbox pkgs; name = "blood-toolchain"; dataPath = ./data.json; }`; no custom Nix logic.
- Components: [blood](../blood/EGM.md) and [blood-skills](../blood-skills/EGM.md).
- With one skill bundle among its components, the output keeps that bundle's plugin manifest and exposes `passthru.skills`.

## Invariants

- Every component key is a toolbox package name and every pin is a version key of that package (`blood-skills` takes its keys from `packages/blood/data.json`); `nix flake check` fails otherwise.
- Nothing enforces that the two components are pinned to the same version. Pin them together, so the skill matches the compiler.
- Versions are integer strings; a new composition is a new version key, existing ones are never edited.
- Available systems are the intersection of the components' `meta.platforms`.

## Side Effects

- None of its own: builds only a symlink farm over the component derivations.

## Verification

Run from the repository root:

```bash
nix build --no-link .#blood-toolchain.default
printf '%s' "$PWD" > .devenv-root
nix flake check --impure --override-input devenv-root "file+file://$PWD/.devenv-root"
```
