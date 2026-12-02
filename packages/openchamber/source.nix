# Shared inputs for the OpenChamber web and desktop packages: the source
# from the build fork's jk/v* tag, and the bun that builds and runs it.
#
# A local change to OpenChamber is a commit on the fork's jk branch, not a
# patch here or an edit to minified dist output
# (packages/openchamber/README.md).
{
  lib,
  bun,
  fetchurl,
  stdenvNoCC,
  openchamberSource,
}:

let
  hashes = lib.importJSON ./hashes.json;
  upstreamPackage = lib.importJSON "${openchamberSource}/package.json";
  inherit (upstreamPackage) version;
  packageManagerBun = lib.removePrefix "bun@" upstreamPackage.packageManager;

  # The dependency fixed-output derivation is produced by `bun install`, and
  # its bytes depend on the bun version. Consumers override jkpkgs' nixpkgs
  # (navi and cedar ship different bun releases), so the bun is pinned here
  # to keep one bunDeps hash valid on every host. It tracks upstream's
  # packageManager pin, which is also the bun the server runs under.
  bunAssets = {
    x86_64-linux = "bun-linux-x64-baseline";
    aarch64-linux = "bun-linux-aarch64";
    aarch64-darwin = "bun-darwin-aarch64";
  };
  bunSources = lib.mapAttrs (
    system: asset:
    fetchurl {
      url = "https://github.com/oven-sh/bun/releases/download/bun-v${hashes.bun.version}/${asset}.zip";
      hash = hashes.bun.hashes.${system};
    }
  ) bunAssets;
  pinnedBun = bun.overrideAttrs (old: {
    version = hashes.bun.version;
    src = bunSources.${stdenvNoCC.hostPlatform.system};
    passthru = old.passthru // {
      sources = bunSources;
    };
  });

in
# An upstream bun bump changes the lockfile contract and the server runtime,
# so it fails evaluation here instead of building against a stale bun.
lib.throwIf (hashes.bun.version != packageManagerBun)
  "openchamber ${version} pins bun@${packageManagerBun}, but packages/openchamber/hashes.json pins bun ${hashes.bun.version}; update bun.version and bun.hashes"
  {
    inherit version;
    # The fetched input itself, for files read at evaluation time (the
    # desktop's Electron pin and gui.nix): a store copy made during
    # evaluation does not exist under `nix flake check --no-build`.
    input = openchamberSource;
    # Named like the release source, so the build directory and every path
    # a bundler embeds from it (/build/openchamber-<version>-source) do not
    # depend on how the input was fetched.
    src = builtins.path {
      path = openchamberSource;
      name = "openchamber-${version}-source";
    };
    bun = pinnedBun;
    inherit (hashes) bunDeps;
  }
