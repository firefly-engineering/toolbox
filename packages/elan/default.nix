{ pkgs, lib, toolbox, toolboxLib }:

# elan, the Lean toolchain manager, built from source so it can carry
# nixpkgs' Linux patch: elan patchelfs the toolchains it downloads, which
# otherwise do not run on NixOS. The patch is taken from nixpkgs' elan
# (already substituted with patchelf, the dynamic linker and cc), not copied.
# The `lean`/`lake` proxy symlinks are deliberately not installed: they would
# shadow toolbox's pinned `lean` in a toolchain.
let
  builders.default = toolboxLib.buildRustPackage {
    inherit pkgs toolbox;
    pname = "elan";
    owner = "leanprover";
    repo = "elan";
    extraArgs = {
      patches = pkgs.elan.patches;
      nativeBuildInputs = [ pkgs.pkg-config pkgs.installShellFiles ];
      buildInputs = [ pkgs.curl pkgs.zlib pkgs.openssl ]
        ++ lib.optional pkgs.stdenv.hostPlatform.isDarwin pkgs.libiconv;
      env.OPENSSL_NO_VENDOR = 1;
      # The binary lives in the read-only store; updates come from data.json.
      buildFeatures = [ "no-self-update" ];

      postInstall = ''
        mv $out/bin/elan-init $out/bin/elan
        # elan completions writes to ~/.elan.
        export HOME=$(mktemp -d)
        installShellCompletion --cmd elan \
          --bash <($out/bin/elan completions bash) \
          --fish <($out/bin/elan completions fish) \
          --zsh <($out/bin/elan completions zsh)
      '';
    };
    meta = with lib; {
      description = "Lean version manager";
      homepage = "https://github.com/leanprover/elan";
      license = with licenses; [ asl20 mit ];
      mainProgram = "elan";
    };
  };
in
toolboxLib.buildPackage { name = "elan"; dataPath = ./data.json; inherit builders; }
