{ pkgs, lib, toolbox, toolboxLib }:

# Mathlib, built with toolbox's pinned Lean. nixpkgs' `leanPackages` scope is
# reused for its Lake build machinery (buildLakePackage, and each dependency's
# recipe); only the inputs move: `lean4` becomes toolbox's lean, and every Lake
# dependency's source moves to the commit mathlib's own lake-manifest.json pins
# at this tag (recorded in data.json as `leanDeps`).
#
# Built from source rather than from mathlib's olean cache: oleans record the
# githash of the Lean that produced them, and toolbox's lean is not upstream's
# release binary.
let
  builders.default = version: versionData:
    let
      deps = versionData.leanDeps;

      pin = name: drv:
        let dep = deps.${name}; in
        drv.overrideAttrs {
          version = "0-unstable-${builtins.substring 0 7 dep.rev}";
          src = pkgs.fetchFromGitHub {
            inherit (dep) owner repo rev;
            hash = dep.sha256;
          };
        };

      scope = pkgs.leanPackages.overrideScope (self: super:
        lib.mapAttrs (name: _: pin name super.${name}) deps
        // {
          lean4 = toolbox.lean.versions.${versionData.lean};

          # ProofWidgets bundles its JS widgets from an npm lockfile.
          proofwidgets = (pin "proofwidgets" super.proofwidgets).overrideAttrs (final: _: {
            npmDeps = pkgs.fetchNpmDeps {
              name = "lean4-proofwidgets-npm-deps";
              inherit (final) src;
              sourceRoot = "source/widget";
              hash = deps.proofwidgets.npmDepsHash;
            };
          });
        });
    in
    # nixpkgs' `mathlib` wraps this in a leantar repack to fit Hydra's output
    # size limit; that is not a constraint here, so build the archive plainly.
    scope.mathlib__archive.overrideAttrs {
      inherit version;
      src = pkgs.fetchFromGitHub {
        owner = "leanprover-community";
        repo = "mathlib4";
        tag = "v${version}";
        hash = versionData.sha256;
      };
      postInstall = "";
    };
in
toolboxLib.buildPackage { name = "mathlib"; dataPath = ./data.json; inherit builders; }
