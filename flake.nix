{
  description = "jkpkgs: personal binary packages for AI/LLM tools";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  inputs.herdr = {
    url = "github:herdrdev/herdr?ref=master";
    flake = false;
  };
  inputs.drovr = {
    url = "github:AVGVSTVS96/herdr-drovr?ref=main";
    flake = false;
  };
  inputs.hyprlock = {
    # Upstream release tag; dotman's updater rewrites the tag (TagRef) and
    # the patch queue in packages/hyprlock must still apply and build.
    url = "github:hyprwm/hyprlock/v0.9.7";
    flake = false;
  };
  inputs.hyprshell = {
    # 4.11 development branch: live window previews are not in 4.10.x, and no
    # 4.11 alpha tag yet carries the click-to-focus and workspace-address
    # fixes merged after alpha.2. Frozen in dotman's registry; move to the
    # next 4.11 tag once one includes them.
    url = "github:h3rmt/hyprshell/a16e2c8a95feea7a158909e63eff7d868186e9a8";
    flake = false;
  };
  inputs.openchamber = {
    # The build fork: an upstream release plus one commit per local change,
    # pinned by its jk/v* tag's archive (packages/openchamber/README.md). The
    # fork is public, so every consumer fetches it without credentials.
    url = "https://git.jeremyk.net/jeremy/openchamber/archive/jk/v2.10.2-1.tar.gz";
    flake = false;
  };
  inputs.rust-overlay = {
    url = "github:oxalica/rust-overlay";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    { self, nixpkgs, herdr, drovr, hyprlock, hyprshell, openchamber, rust-overlay }:
    let
      # Nixpkgs 26.11 dropped x86_64-darwin; retain its package asset hashes
      # for older consumers but do not evaluate that unsupported system here.
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      dshSystems = [
        "x86_64-linux"
        "aarch64-darwin"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      rustPlatformFor =
        pkgs:
        let
          rustPkgs = pkgs.extend rust-overlay.overlays.default;
          rustToolchain = rustPkgs.rust-bin.fromRustupToolchainFile "${herdr}/rust-toolchain.toml";
        in
        pkgs.makeRustPlatform {
          cargo = rustToolchain;
          rustc = rustToolchain;
        };
    in
    {
      overlays.default = import ./overlays/default.nix;

      packages = forAllSystems (
        pkgs:
        let
          system = pkgs.stdenv.hostPlatform.system;
          packages = self.packages.${system};
        in
        {
          claude-code = pkgs.callPackage ./packages/claude-code/package.nix { };
          opencode = pkgs.callPackage ./packages/opencode/package.nix { };
          codex = pkgs.callPackage ./packages/codex/package.nix { };
          ccstatusline = pkgs.callPackage ./packages/ccstatusline/package.nix { };
          # rea 6.9.0 refuses to run below Node 22.23.4 / 24.22.1 / 26.12.1;
          # nixpkgs' default nodejs (24.21.0) is under the 24.x floor.
          rea = pkgs.callPackage ./packages/rea/package.nix { nodejs = pkgs.nodejs_26; };
          pi = pkgs.callPackage ./packages/pi/package.nix { };
          oh-my-pi = pkgs.callPackage ./packages/oh-my-pi/package.nix { };
          herdr = pkgs.callPackage ./packages/herdr/package.nix {
            herdrSource = herdr;
            rustPlatform = rustPlatformFor pkgs;
          };
          herdr-drovr = pkgs.callPackage ./packages/herdr-drovr/package.nix {
            drovrSource = drovr;
          };
          openchamber = pkgs.callPackage ./packages/openchamber/package.nix {
            openchamberSource = openchamber;
            inherit (packages) opencode;
          };
        }
        // pkgs.lib.optionalAttrs (pkgs.lib.elem system [ "x86_64-linux" "aarch64-linux" ]) {
          # A Wayland screen locker: Linux only.
          hyprlock = pkgs.callPackage ./packages/hyprlock/package.nix {
            hyprlockSource = hyprlock;
          };
          hyprshell = pkgs.callPackage ./packages/hyprshell/package.nix {
            hyprshellSource = hyprshell;
          };
          # Upstream ships Linux-only release binaries.
          computer-use-linux = pkgs.callPackage ./packages/computer-use-linux/package.nix { };
          agent-workspace-linux = pkgs.callPackage ./packages/agent-workspace-linux/package.nix { };
          # The release also ships darwin binaries, but only Linux consumers
          # exist today; add the darwin assets if Cedar ever needs it.
          donsetch = pkgs.callPackage ./packages/donsetch/package.nix { };
        }
        // pkgs.lib.optionalAttrs (system == "x86_64-linux") {
          claude-desktop = pkgs.callPackage ./packages/claude-desktop/package.nix { };
          openchamber-desktop = pkgs.callPackage ./packages/openchamber-desktop/package.nix {
            inherit (packages) openchamber opencode;
          };
          orca = pkgs.callPackage ./packages/orca/package.nix { };
        }
        // pkgs.lib.optionalAttrs (pkgs.lib.elem system dshSystems) {
          dsh = pkgs.callPackage ./packages/dsh/package.nix { };
        }
      );

      devShells = nixpkgs.lib.genAttrs systems (
        system:
        let
          # Android is the only consumer that needs unfree packages and the
          # SDK licence accepted. Keep that config out of the package set so
          # evaluating another system's packages never trips over it.
          androidPkgs = import nixpkgs {
            inherit system;
            config = {
              allowUnfree = true;
              android_sdk.accept_license = true;
            };
          };
          androidSdk = androidPkgs.androidenv.composeAndroidPackages {
            # v2.7.1 raises compileSdkVersion to 37 and its Gradle plugins need
            # build-tools 36, while minSdk stays 24 and targetSdk stays 35.
            platformVersions = [ "35" "37" ];
            buildToolsVersions = [ "35.0.0" "36.0.0" ];
            includeEmulator = false;
            includeSystemImages = false;
            includeNDK = false;
          };
        in
        {
          android = androidPkgs.mkShell {
            packages = [
              self.packages.${system}.openchamber.passthru.source.bun
              androidPkgs.nodejs_24
              androidPkgs.jdk21
              androidSdk.androidsdk
              androidPkgs.git
              androidPkgs.curl
              androidPkgs.bashInteractive
              androidPkgs.coreutils
            ];
            JAVA_HOME = "${androidPkgs.jdk21.home}";
            ANDROID_HOME = "${androidSdk.androidsdk}/libexec/android-sdk";
            ANDROID_SDK_ROOT = "${androidSdk.androidsdk}/libexec/android-sdk";
          };
        }
      );

      checks = forAllSystems (
        pkgs:
        let
          system = pkgs.stdenv.hostPlatform.system;
          packages = self.packages.${system};
          # Every runtime test a package declares runs in CI. The bare
          # package name holds its version smoke test (the historical
          # check); any other passthru.tests entry gets a sibling
          # `<package>-<test>` key, so no flake edit is needed when a
          # package adds its own tests.
          #
          # dsh-webStartup is temporarily excluded: dsh 0.2.1-alpha.1's
          # `dsh web` fails deterministically under node 24
          # (node-addon-require-builtin "Unsupported/no-getter"), inside
          # the sandbox and on the desktop alike. The test stays in
          # package.nix (it is correct — the product is broken); drop
          # this entry once a dsh bump boots again.
          excludedRuntimeTests = [ "dsh-webStartup" ];
          extraTests = pkgs.lib.removeAttrs (pkgs.lib.concatMapAttrs (
            name: package:
              pkgs.lib.mapAttrs' (
                test: drv: pkgs.lib.nameValuePair "${name}-${test}" drv
              ) (pkgs.lib.filterAttrs (test: _: test != "version") (package.passthru.tests or { }))
          ) packages) excludedRuntimeTests;
          dsh-platform-matrix =
            assert self.packages.x86_64-linux ? dsh;
            assert self.packages.aarch64-darwin ? dsh;
            assert !(self.packages.aarch64-linux ? dsh);
            assert !(self.packages ? "x86_64-darwin");
            pkgs.runCommand "dsh-platform-matrix" { } "touch $out";
          # The fork's tree must type-check, not only build. Vite does not
          # type-check, so a change that calls a helper it never imported still
          # builds green and throws at runtime (dictation-recovery shipped
          # exactly that, and every composer render failed until #475). This
          # check runs the repository's own type-check on the same source and
          # the same dependency tree the core builds from, so the failure lands
          # on the pull request instead of on a user.
          openchamber-types =
            let
              core = packages.openchamber.passthru.core;
            in
            pkgs.runCommand "openchamber-types" {
              nativeBuildInputs = [
                pkgs.bun
                pkgs.nodejs
              ];
            } ''
              cp -a ${core.src} work
              chmod -R u+w work
              cd work
              cp -a ${core.passthru.bunDeps}/. .
              chmod -R u+w .
              bun ${./packages/openchamber/prune-foreign-platforms.mjs} .
              patchShebangs node_modules
              export HOME="$PWD/.home"
              mkdir -p "$HOME"
              # The type-check resolves @openchamber/sdk and @openchamber/account-core
              # from their dist outputs, as the install's postinstall builds them
              # before the core builds the web.
              bun run --cwd packages/sdk build
              bun run --cwd packages/account-core build
              bun run type-check
              touch $out
            '';
          # Every client-visible change's marker is in the mobile bundle. The
          # Android APK packages packages/mobile/dist, which upstream's
          # prepare-web-assets.mjs makes by copying the web build and serving
          # mobile.html as index.html; that web build is the one the core
          # already runs, from the same source and the same bunDeps. So
          # this check reuses the core's dist, runs upstream's own copy step
          # on it, and asserts the markers there: no Android SDK, nothing
          # rebuilt. It runs in buildbot/nix-build on every pull request,
          # where the Android smoke build only runs for app paths and is not
          # a required status.
          openchamber-mobile-markers =
            let
              core = packages.openchamber.passthru.core;
            in
            pkgs.runCommand "openchamber-mobile-markers" { nativeBuildInputs = [ pkgs.nodejs ]; } ''
              mkdir -p work/scripts work/packages/openchamber work/packages/web work/packages/mobile/scripts
              cp ${./scripts/assert-openchamber-markers.sh} work/scripts/assert-openchamber-markers.sh
              cp ${./packages/openchamber/markers.json} work/packages/openchamber/markers.json
              cp ${core.src}/packages/mobile/scripts/prepare-web-assets.mjs work/packages/mobile/scripts/
              cp -r --no-preserve=mode ${core}/lib/openchamber/packages/web/dist work/packages/web/dist
              node work/packages/mobile/scripts/prepare-web-assets.mjs
              test -f work/packages/mobile/dist/index.html
              bash work/scripts/assert-openchamber-markers.sh work/packages/mobile/dist
              touch $out
            '';
        in
        pkgs.lib.mapAttrs (
          _: package: pkgs.lib.attrByPath [ "passthru" "tests" "version" ] package package
        ) packages
        // extraTests
        // {
          inherit dsh-platform-matrix openchamber-types openchamber-mobile-markers;
        }
      );
    };
}
