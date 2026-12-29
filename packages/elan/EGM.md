# elan

## Overview

Packages [elan](https://github.com/leanprover/elan), the Lean toolchain manager, built from the tagged source with `toolboxLib.buildRustPackage` so that it can carry nixpkgs' patches.

## Interface

- Registry entry `toolbox.elan` (stamp `kind = "package"`). Versions and default: see `data.json`.
- Installs: `bin/elan` (upstream's `elan-init`, renamed) and bash/fish/zsh completions. No `lean` or `lake` proxies.
- Cross-package dependency: `toolbox.rust.versions.${versionData.rust}` (pin: see `data.json`).

## Invariants

- Each version entry carries `sha256` (`--unpack` hash of the `v<version>` tag), `cargoHash` and `rust`.
- `patches` is `pkgs.elan.patches`, taken from nixpkgs and not copied: it makes elan patchelf the toolchains it downloads, which otherwise do not run on NixOS. They must apply to the version built here, so a bump of elan or of nixpkgs can break the build.
- The `lean`/`lake` proxy symlinks are deliberately left out: they would shadow toolbox's pinned [lean](../lean/EGM.md) in a toolchain.
- Built with the `no-self-update` feature: updates come from `data.json`.

## Side Effects

- Build time: fixed-output fetches of the source and crate dependencies. `postInstall` runs the built binary to generate completions, with a temporary `HOME`.
- Runtime: elan downloads and manages Lean toolchains outside the Nix store (`~/.elan` by default).

## Verification

Run from the repository root:

```bash
nix build --no-link .#elan.default
printf '%s' "$PWD" > .devenv-root
nix flake check --impure --override-input devenv-root "file+file://$PWD/.devenv-root"
```
