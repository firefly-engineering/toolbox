{
  description = "Toolbox: self-contained package registry for turnkey";

  nixConfig = {
    extra-substituters = [
      "https://firefly-toolbox.cachix.org"
      "https://nix-cache.firefly.engineering"
    ];
    extra-trusted-public-keys = [
      "firefly-toolbox.cachix.org-1:4RgCoc0+CS7QhRarG109VmWlnlYi+rQ5JYrCsRP5aK8="
      "nix-cache.firefly.engineering-1:1fSDm8pYmZv1D3Lh01rjH98hF1cXShcpRJwyLa2FDLQ="
    ];
  };

  inputs = {
    nix-pins.url = "github:firefly-engineering/nix-pins";
    nixpkgs.follows = "nix-pins/nixpkgs";
    devenv.url = "github:cachix/devenv";
    devenv.inputs.flake-compat.follows = "nix-pins/flake-compat";
    devenv.inputs.flake-parts.follows = "nix-pins/flake-parts";
    devenv.inputs.nixpkgs.follows = "nix-pins/nixpkgs";
    devenv.inputs.crate2nix.follows = "";
    devenv.inputs.ghostty.follows = "";
    devenv.inputs.nix.follows = "";
    devenv.inputs.nixd.follows = "";

    devenv-root = {
      url = "file+file:///dev/null";
      flake = false;
    };
    teller.url = "github:firefly-engineering/teller";
    teller.inputs.nix-pins.follows = "nix-pins";

    # Python applications are built from upstream's committed uv.lock
    # (toolboxLib.buildUvApplication), never from nixpkgs' python package set.
    pyproject-nix.url = "github:pyproject-nix/pyproject.nix";
    pyproject-nix.inputs.nixpkgs.follows = "nixpkgs";
    uv2nix.url = "github:pyproject-nix/uv2nix";
    uv2nix.inputs.nixpkgs.follows = "nixpkgs";
    uv2nix.inputs.pyproject-nix.follows = "pyproject-nix";
    pyproject-build-systems.url = "github:pyproject-nix/build-system-pkgs";
    pyproject-build-systems.inputs.nixpkgs.follows = "nixpkgs";
    pyproject-build-systems.inputs.pyproject-nix.follows = "pyproject-nix";
    pyproject-build-systems.inputs.uv2nix.follows = "uv2nix";
  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      devenv,
      devenv-root,
      teller,
      ...
    }:
    let
      # x86_64-darwin is absent deliberately: nixpkgs 26.11 dropped it, so
      # `nixpkgs.legacyPackages.x86_64-darwin` throws on import and every
      # output for that system was already broken. Advertising it only made
      # the breakage silent.
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];

      forAllSystems =
        f:
        builtins.listToAttrs (
          map (system: {
            name = system;
            value = f system;
          }) systems
        );

      toolboxLibFor = system: import ./lib { inherit (nixpkgs.legacyPackages.${system}) lib; };

      # Every advertised system's registry, paired with the platform to test
      # availability against. Consumed by both the checks and the manifest,
      # which need the same cross-system view.
      systemRegistries = map (system: {
        inherit system;
        registry = self.registry.${system};
        hostPlatform = nixpkgs.legacyPackages.${system}.stdenv.hostPlatform;
      }) systems;

      # A canned shell's view of a toolchain at its default version: the
      # toolchain, preceded on PATH by wrappers for the tools in it that ignore
      # SSL_CERT_FILE. Each bridged tool was measured failing behind a
      # TLS-intercepting proxy (toolbox#10), on darwin only: on Linux cargo and
      # pip already follow SSL_CERT_FILE, as do uv, curl, git, node and
      # cargo-upgrade everywhere, so they get no wrapper.
      shellToolchain =
        system: name:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          reg = self.registry.${system};
          package = reg.${name}.versions.${reg.${name}.default};
          bridges = {
            rust-toolchain = {
              var = "CARGO_HTTP_CAINFO";
              executables = [ "cargo" ];
            };
            python-toolchain = {
              var = "REQUESTS_CA_BUNDLE";
              executables = [
                "pip"
                "pip3"
                "pip3.*"
              ];
            };
          };
        in
        pkgs.lib.optional (pkgs.stdenv.hostPlatform.isDarwin && bridges ? ${name}) (
          (toolboxLibFor system).sslCertBridge ({ inherit pkgs package; } // bridges.${name})
        )
        ++ [ package ];

      # Both flake package outputs come from one place in lib, so the naming
      # contract (version dots to underscores, bare name means the default
      # version) has a single owner.
      outputsFor =
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          toolboxLib = import ./lib { inherit (pkgs) lib; };
        in
        toolboxLib.registryOutputs {
          inherit pkgs;
          registry = self.registry.${system};
        };
    in
    {
      # Teller-compatible overlay for registry composition
      overlays.default = teller.lib.mkRegistryOverlay (final: prev: self.registry.${prev.stdenv.system});

      # Full versioned registry (turnkey-compatible)
      registry = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          lib = pkgs.lib;
          toolboxLib = import ./lib {
            inherit lib;
            pythonInputs = { inherit (inputs) pyproject-nix uv2nix pyproject-build-systems; };
          };
          packageDirs = lib.filterAttrs (n: v: v == "directory") (builtins.readDir ./packages);
          toolbox = builtins.mapAttrs (
            name: _:
            import ./packages/${name} {
              inherit
                pkgs
                lib
                toolbox
                toolboxLib
                ;
            }
          ) packageDirs;
        in
        toolbox
      );

      # Both package outputs come from one place in lib, so the naming contract
      # (version dots to underscores, bare name means default) has a single
      # owner. legacyPackages rather than packages for the nested one because
      # `nix flake check` requires the packages output to be flat.
      #
      #   nix build .#go.1_25_6   (nested)
      #   nix build .#go-1_25_6   (flat)
      #   nix build .#go          (flat, the default version)
      legacyPackages = forAllSystems (system: (outputsFor system).nested);

      packages = forAllSystems (system: (outputsFor system).flat);

      # Eval-time registry invariants for every system the flake advertises.
      # Building all packages only ever gated x86_64-linux; this gates the
      # others too, in seconds rather than an hour.
      #
      # Each system's check forces *all* systems, and its result derivation is
      # native, so plain `nix flake check` on any one machine covers the whole
      # registry. Do not reach for `--all-systems` here: that asks the runner
      # to build the other systems' check derivations, which fails on platform
      # mismatch.
      checks = forAllSystems (system: {
        registry = (toolboxLibFor system).checkRegistry {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit systemRegistries;
          packagesDir = ./packages;
        };
      });

      # Checks that build real toolchains, so they would turn the seconds-long
      # `nix flake check` into minutes. cachix.yml builds them, next to the
      # toolchains it already builds:
      #
      #   nix build .#integrationChecks.<system>.ssl-cert-bridge
      integrationChecks = forAllSystems (system: {
        ssl-cert-bridge = (toolboxLibFor system).checkSslCertBridge {
          pkgs = nixpkgs.legacyPackages.${system};
          path = nixpkgs.lib.concatMap (shellToolchain system) [
            "rust-toolchain"
            "python-toolchain"
            "go-toolchain"
          ];
        };
      });

      # The registry serialised for the docs generator: `nix eval .#manifest --json`.
      # Spans every advertised system, because platform availability is decided
      # by meta.platforms and a single-system manifest would be silently wrong.
      manifest = (toolboxLibFor (builtins.head systems)).registryManifest {
        inherit systemRegistries;
      };

      # Flake templates for downstream consumers
      templates = {
        default = {
          path = ./templates/devshell;
          description = "Dev shell with toolbox packages";
        };
        devshell = {
          path = ./templates/devshell;
          description = "Dev shell with toolbox packages";
        };
        go = {
          path = ./templates/go;
          description = "Go project with toolbox Go toolchain";
        };
        rust = {
          path = ./templates/rust;
          description = "Rust project with toolbox Rust toolchain";
        };
      };

      # `default` is this repo's own shell, via devenv (activated by direnv).
      #
      # The others are canned shells, one per kind of project, meant to be
      # referenced from outside (`github:firefly-engineering/toolbox#go`) by a
      # project with no flake of its own. They are plain mkShell, with no devenv
      # root, so `inputDerivation` builds anywhere and the closure is usable
      # read-only.
      devShells = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          reg = self.registry.${system};
          beadwork = reg.beadwork.versions.${reg.beadwork.default};
          vcs-toolchain = reg.vcs-toolchain.versions.${reg.vcs-toolchain.default};
          just = reg.just.versions.${reg.just.default};
          nix = reg.nix.versions.${reg.nix.default};

          # What any project needs, and nothing for a language: VCS, just, and
          # the shell utilities a build script expects.
          basePackages = [
            vcs-toolchain
            just
            pkgs.bashInteractive
            pkgs.coreutils
            pkgs.findutils
            pkgs.diffutils
            pkgs.gnugrep
            pkgs.gnused
            pkgs.gawk
            pkgs.gnutar
            pkgs.gzip
            pkgs.xz
            pkgs.unzip
            pkgs.which
            pkgs.gnumake
            pkgs.curl
            pkgs.jq
          ];

          canned =
            toolchains:
            pkgs.mkShell {
              packages = pkgs.lib.concatMap (shellToolchain system) toolchains ++ basePackages;
            };
        in
        {
          base = canned [ ];
          go = canned [ "go-toolchain" ];
          python = canned [ "python-toolchain" ];
          rust = canned [ "rust-toolchain" ];
          typescript = canned [ "js-toolchain" ];

          default = devenv.lib.mkShell {
            inherit inputs pkgs;
            modules = [
              {
                devenv.root =
                  let
                    devenvRootFileContent = builtins.readFile inputs.devenv-root.outPath;
                  in
                  pkgs.lib.mkIf (devenvRootFileContent != "") devenvRootFileContent;

                packages = [
                  beadwork
                  vcs-toolchain
                  just
                  nix
                ];

                languages.nix.enable = true;
                languages.python.enable = true;
              }
            ];
          };
        }
      );
    };
}
