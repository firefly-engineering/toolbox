{ pkgs, lib, toolbox, toolboxLib }:

# Blood ships as a tree: `blood` finds its precompiled standard library in the
# `std-store` directory beside the real binary, so the archive is installed
# whole under lib/blood and bin/ only points into it.
#
# The std-store is sealed against the exact bytes of the compiler executable, so
# patching `blood` for Linux invalidates the shipped one. It is resealed with the
# patched compiler from the pinned source, the step upstream's own release script
# (tools/build-linux-compiler-release.sh) ends with. That runs the compiler at
# build time: an x86_64-linux builder needs an x86-64-v3 (AVX2) CPU.
#
# data.json's `owner`/`repo`/`rev`/`sha256` pin that source, which `blood-skills`
# reads too; `<system>.sha256` pins the release archives.
let
  inherit (pkgs.stdenv.hostPlatform) system isLinux;

  # No Intel macOS build upstream.
  platforms = {
    "x86_64-linux" = "linux-x86_64";
    "aarch64-linux" = "linux-arm64";
    "aarch64-darwin" = "macos-arm64";
  };

  builders.default = version: versionData:
    let
      source = pkgs.fetchFromGitHub {
        inherit (versionData) owner repo rev;
        hash = versionData.sha256;
      };

      # Run through the bin/ wrapper so it links with the clang users get. With
      # pkgs.clang in nativeBuildInputs, Blood picks the unwrapped clang that
      # comes with it, which cannot find the C runtime files.
      resealStdStore = ''
        rm -r $out/lib/blood/std-store
        cp -R --no-preserve=mode ${source} $NIX_BUILD_TOP/blood-src
        (
          cd $NIX_BUILD_TOP/blood-src
          export HOME=$NIX_BUILD_TOP/home
          mkdir -p $HOME
          $out/bin/blood build --std-store $out/lib/blood/std-store
        )
      '';
    in
    pkgs.stdenv.mkDerivation (toolboxLib.unpackFlat // {
      pname = "blood";
      inherit version;

      src = pkgs.fetchurl {
        url = "https://github.com/anomalyco/blood/releases/download/v${version}/blood-${version}-${platforms.${system}}.tar.gz";
        hash = versionData.${system}.sha256;
      };

      dontConfigure = true;
      dontBuild = true;
      dontStrip = true;

      nativeBuildInputs = [ pkgs.makeWrapper ]
        ++ lib.optionals isLinux [ pkgs.autoPatchelfHook ];
      # Patched explicitly in installPhase; a second pass must not touch `blood`.
      dontAutoPatchelf = true;
      dontPatchELF = true;
      buildInputs = lib.optionals isLinux [ pkgs.stdenv.cc.cc.lib ];

      # Blood compiles and links through clang. macOS uses the Xcode Command
      # Line Tools; on Linux provide one, after any clang the user already has.
      installPhase = ''
        runHook preInstall
        mkdir -p $out/lib/blood $out/bin
        cp -R . $out/lib/blood/
        ${lib.optionalString isLinux "autoPatchelf $out/lib/blood"}
        for bin in blood blood-dev; do
          makeWrapper $out/lib/blood/$bin $out/bin/$bin ${
            lib.optionalString isLinux "--suffix PATH : ${lib.makeBinPath [ pkgs.clang ]}"
          }
        done
        ${lib.optionalString isLinux resealStdStore}
        runHook postInstall
      '';

      meta = {
        description = "Memory-safe systems programming language without a garbage collector";
        homepage = "https://blood-lang.org";
        license = lib.licenses.mit;
        mainProgram = "blood";
        platforms = lib.attrNames platforms;
      };
    });
in
toolboxLib.buildPackage { name = "blood"; dataPath = ./data.json; inherit builders; }
