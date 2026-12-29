# blood

## Overview

Packages [Blood](https://blood-lang.org), a memory-safe systems programming language, from upstream's prebuilt release archives with a custom `stdenv.mkDerivation`. Not `buildPrebuiltBinary`: the whole tree is installed, and on Linux the standard library store is rebuilt.

## Interface

- Registry entry `toolbox.blood` (stamp `kind = "package"`). Versions and default: see `data.json`.
- Builder: one `default` builder passed to `toolboxLib.buildPackage`.
- Installs: the archive whole under `lib/blood/`, and `bin/blood` and `bin/blood-dev` as `makeWrapper` wrappers into it.
- Platforms (`meta.platforms`): x86_64-linux, aarch64-linux, aarch64-darwin.
- [blood-skills](../blood-skills/EGM.md) reads this package's `data.json` for its source pin.

## Invariants

- Each version entry carries `<system>.sha256` per platform (raw `fetchurl` hash of the release archive) and `owner`, `repo`, `rev`, `sha256` (`--unpack` hash of the source at `rev`). `rev` must be the source the release `v<version>` was built from: nothing checks this.
- `blood` looks for `std-store` beside the real binary, so the tree stays together and `bin/` only points into it.
- The shipped `std-store` is sealed against the exact bytes of the compiler. Patching `blood` on Linux invalidates it, so it is removed and rebuilt from the pinned source with the patched compiler. `autoPatchelf` runs once, by hand, before that; no later pass may modify `blood`.
- The rebuild goes through the `bin/blood` wrapper, so it links with a wrapped clang, as at run time. On Linux the wrapper appends nixpkgs' clang to `PATH`, so a clang the user already has takes precedence. macOS relies on the Xcode Command Line Tools.

## Side Effects

- Build time only: fixed-output fetch of the release archive, plus the source on Linux.
- On Linux the build runs the packaged compiler. An x86_64-linux builder needs an x86-64-v3 (AVX2) CPU.

## Verification

Run from the repository root:

```bash
nix build --no-link .#blood.default
printf '%s' "$PWD" > .devenv-root
nix flake check --impure --override-input devenv-root "file+file://$PWD/.devenv-root"
```
