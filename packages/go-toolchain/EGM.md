# go-toolchain

## Overview
A toolchain meta-package that bundles a pinned set of Go tools into one `symlinkJoin` via `toolboxLib.buildToolchain`. It contains no build logic of its own.

## Interface
- `default.nix`: `toolboxLib.buildToolchain { inherit toolbox pkgs; name = "go-toolchain"; dataPath = ./data.json; }`.
- Registry stamp `kind = "toolchain"`, with `components` per version.
- Version keys are integer strings. Versions, default and component pins: see `data.json`.
- Components: [go](../go/EGM.md), [golangci-lint](../golangci-lint/EGM.md), [gopls](../gopls/EGM.md), [gotestsum](../gotestsum/EGM.md), [go-licenses](../go-licenses/EGM.md). `gotestsum` and `go-licenses` are components from version 4.
- Output: union of the components' `bin/` (and other) trees; available only on systems every component supports.

## Invariants
- Component keys must match toolbox package names exactly and each pin must be an existing version of that package (`nix flake check` fails otherwise).
- No `_meta.releases`: there is no upstream for a toolchain.

## Side Effects
- None of its own; building it builds or substitutes each component. No runtime side effects.

## Verification
- Run: `nix build .#go-toolchain.default` (or `.#go-toolchain.<version_underscored>` for a specific version)
- Run: `nix flake check --impure --override-input devenv-root "file+file://$PWD/.devenv-root"` from the repo root after writing `$PWD` to `.devenv-root` (registry gate; see `AGENTS.md`, Verification Checklist)
