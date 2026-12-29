# open-ontologies

## Overview

Packages [open-ontologies](https://github.com/fabio-rovai/open-ontologies), an engine and MCP server for planning, applying and rolling back ontology changes. A hybrid package: the prebuilt release binary where the version has one for the host system, a Rust source build of the same tag otherwise.

## Interface

- Registry entry `toolbox.open-ontologies` (stamp `kind = "package"`). Versions and default: see `data.json`.
- Builder: one `default` builder that picks `buildPrebuiltBinary` if `versionData` has a `<system>` key, else `buildRustPackage`.
- Installs: `bin/open-ontologies` (the prebuilt path; the source path installs the crate's binaries).
- Prebuilt systems: x86_64-linux and aarch64-darwin. Upstream releases no aarch64-linux asset.
- Cross-package dependency, source path only: `toolbox.rust.versions.${versionData.rust}` (pin: see `data.json`).
- Its `data.json` is also read by [open-ontologies-checkers](../open-ontologies-checkers/EGM.md) and [open-ontologies-skills](../open-ontologies-skills/EGM.md).

## Invariants

- Each version entry carries `<system>.sha256` per prebuilt system, `sha256` (`--unpack` hash of the source), `rust` and `cargoHash`.
- This builder uses none of `owner`, `repo`, `rev` and `lean`: both sibling packages read the first three, and only the checkers read `lean`. The source build fetches the tag `v<version>` with the same `sha256`, so `rev` must be that tag's commit.
- The prebuilt binary links OpenSSL (`extraLibs`); the source build also needs `bindgenHook` for the RocksDB bindings.

## Side Effects

- Build time only: fixed-output fetch of the release binary, or of the source and crate dependencies.

## Verification

Run from the repository root:

```bash
nix build --no-link .#open-ontologies.default
printf '%s' "$PWD" > .devenv-root
nix flake check --impure --override-input devenv-root "file+file://$PWD/.devenv-root"
```
