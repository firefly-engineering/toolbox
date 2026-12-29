# mathlib

## Overview

Packages [mathlib](https://github.com/leanprover-community/mathlib4), built from source with toolbox's pinned Lean through nixpkgs' `leanPackages` scope (its Lake build machinery and per-dependency recipes).

## Interface

- Registry entry `toolbox.mathlib` (stamp `kind = "package"`). Versions and default: see `data.json`.
- Builder: one `default` builder that overrides `pkgs.leanPackages` and builds `mathlib__archive` from the `v<version>` tag.
- Cross-package dependency: `toolbox.lean.versions.${versionData.lean}` (see [lean](../lean/EGM.md); pin: see `data.json`).

## Invariants

- Each version entry carries `sha256` (`--unpack` hash of the tag), `lean` and `leanDeps`.
- `leanDeps` maps a `leanPackages` attribute name to `{ owner, repo, rev, sha256 }`: the commits mathlib's own `lake-manifest.json` pins at that tag. Update it from the manifest on every bump.
- `leanDeps.proofwidgets` also carries `npmDepsHash`, for the npm lockfile of its JS widgets (`widget/`).
- Built from source, not from mathlib's olean cache: oleans record the githash of the Lean that produced them, and toolbox's Lean is not upstream's release binary.
- `postInstall` is emptied: nixpkgs' leantar repack exists for Hydra's output size limit, which does not apply here.

## Side Effects

- Build time only: fixed-output fetches of mathlib, its Lake dependencies and the ProofWidgets npm dependencies, then a long Lean build.

## Verification

Run from the repository root:

```bash
nix build --no-link .#mathlib.default
printf '%s' "$PWD" > .devenv-root
nix flake check --impure --override-input devenv-root "file+file://$PWD/.devenv-root"
```
