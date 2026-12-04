{
  lib,
  hyprlock,
  hyprlockSource,
  runCommand,
}:

# hyprlock from its upstream release tag (the `hyprlock` input, pinned in
# flake.nix and moved by dotman's updater) with nixpkgs' build recipe and a
# local patch queue. Drift fails closed at build time.
#
# 1. fingerprint-recovery: after a long suspend the reader can fail the first
#    transfer on the claim hyprlock kept across sleep, which hyprlock 0.9.7
#    turns into "Fingerprint auth disabled" for the rest of the lock. Rebuild
#    the session instead (release, look the device up, claim, verify), with a
#    bounded backoff. Same change as the `fingerprint-recovery` branch on
#    upstream main in the custody mirror (forgejo:jeremy/hyprlock); this is
#    its v0.9.7 backport.
#
# Regenerate from the custody mirror's `jk/v<version>` branch:
#   git format-patch -1 --no-signature --stdout > patches/fingerprint-recovery.patch
hyprlock.overrideAttrs (
  finalAttrs: old: {
    version = lib.fileContents "${hyprlockSource}/VERSION";
    src = hyprlockSource;

    patches = (old.patches or [ ]) ++ [
      ./patches/fingerprint-recovery.patch
    ];

    # The recovery budget is plain C++; test it against the patched header.
    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      $CXX -std=c++23 -Wall -Wextra -Werror \
        -I"$NIX_BUILD_TOP/$sourceRoot/src/auth" \
        ${./tests/fingerprint-recovery.cpp} -o fingerprint-recovery-test
      ./fingerprint-recovery-test
      runHook postInstallCheck
    '';

    passthru = (old.passthru or { }) // {
      tests.version = runCommand "hyprlock-version" { } ''
        ${finalAttrs.finalPackage}/bin/hyprlock --version | grep -F "${finalAttrs.version}" > /dev/null
        touch $out
      '';
    };

    meta = old.meta // {
      description = "${old.meta.description} (fingerprint recovery patch)";
    };
  }
)
