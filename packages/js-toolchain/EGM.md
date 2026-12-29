# js-toolchain

## Overview

JavaScript toolchain (`nodejs`, `biome`, `bun`, `pnpm`) assembled with `toolboxLib.buildToolchain`.
Source: `default.nix` (builder) and `data.json` (version metadata).

## Interface

- Registry entry `toolbox.js-toolchain` (stamp `kind = "toolchain"`, `components` per version). Versions, default and component pins: see `data.json`.
- Builder: `toolboxLib.buildToolchain { inherit toolbox pkgs; name = "js-toolchain"; dataPath = ./data.json; }`; no custom Nix logic.

## Invariants

- Every component key is a toolbox package name and every pin is a version key in that package's `data.json`; `nix flake check` fails otherwise.
- Versions are integer strings; a new composition is a new version key, existing ones are never edited.
- Available systems are the intersection of the components' `meta.platforms`.
- Versions from 6 have a `pnpm` component.

## Side Effects

- None of its own: builds only symlink farms over component derivations, whose fetches are fixed-output.

## Verification

Run from the repository root:

```bash
nix build --no-link .#js-toolchain.default
printf '%s' "$PWD" > .devenv-root
nix flake check --impure --override-input devenv-root "file+file://$PWD/.devenv-root"
```

The flake exposes only x86_64-linux, aarch64-linux and aarch64-darwin.
