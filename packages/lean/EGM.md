# lean

## Overview

Packages [Lean 4](https://github.com/leanprover/lean4) (`lean`, `lake`, `leanc`), built from source by overriding nixpkgs' `lean4` recipe with the pinned tag. Upstream's prebuilt Linux release is not used: programs it compiles link against its bundled glibc stubs and do not run in the Nix sandbox.

## Interface

- Registry entry `toolbox.lean` (stamp `kind = "package"`). Versions and default: see `data.json`.
- Builder: one `default` builder, `pkgs.lean4.overrideAttrs`.
- Consumed by [mathlib](../mathlib/EGM.md), [open-ontologies-checkers](../open-ontologies-checkers/EGM.md) and [lean-toolchain](../lean-toolchain/EGM.md).

## Invariants

- Each version entry carries `sha256` (`--unpack` hash of the `v<version>` tag).
- nixpkgs' `patches` are dropped and its `postPatch` is replaced. The new `postPatch` records the tag as `GIT_SHA1` and points the hardcoded mimalloc paths at the vendored source; `--replace-fail` makes the build fail if those lines change upstream. `cmakeFlags` points FetchContent at the same source (`FETCHCONTENT_SOURCE_DIR_MIMALLOC`).
- OpenSSL is added to `buildInputs`.
- Everything else comes from nixpkgs' recipe, so a nixpkgs bump can change the derivation.

## Side Effects

- Build time only: fixed-output source fetch, then a full compiler build.

## Verification

Run from the repository root:

```bash
nix build --no-link .#lean.default
printf '%s' "$PWD" > .devenv-root
nix flake check --impure --override-input devenv-root "file+file://$PWD/.devenv-root"
```
