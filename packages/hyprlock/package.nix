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
# 2. background-alpha: a scaled, blurred or transformed background went
#    through a framebuffer with two bits of alpha, so a translucent overlay
#    image with an alpha gradient came out as four hard bands. RGBA16F, like
#    hyprlock's other widget framebuffers.
# 3. lookup-off-lock-frame: the username lookup ran on the main thread before
#    the lock frame, and every label looked the user up on each update. With
#    NSS stalled (nsncd's workers stuck on DNS after Wi-Fi drops at suspend)
#    the frame came too late, sleep went ahead and the desktop showed on wake.
#    Look the user up on the PAM thread, and in labels only for $USER/$DESC.
#    Upstream's #1091 (lock requested before auth init, after 0.9.7) is not
#    needed with it: here the lookup leaves the main thread altogether.
# 2 and 3 are the `lock-frame-fixes` branch on the custody mirror's main; these
# are their v0.9.7 backports.
#
# Regenerate from the custody mirror's `jk/v<version>` branch:
#   git format-patch -1 --no-signature --stdout HEAD~2 > patches/fingerprint-recovery.patch
#   git format-patch -1 --no-signature --stdout HEAD~1 > patches/background-alpha.patch
#   git format-patch -1 --no-signature --stdout HEAD > patches/lookup-off-lock-frame.patch
hyprlock.overrideAttrs (
  finalAttrs: old: {
    version = lib.fileContents "${hyprlockSource}/VERSION";
    src = hyprlockSource;

    patches = (old.patches or [ ]) ++ [
      ./patches/fingerprint-recovery.patch
      ./patches/background-alpha.patch
      ./patches/lookup-off-lock-frame.patch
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
      description = "${old.meta.description} (fingerprint recovery, background alpha and lock-frame lookup patches)";
    };
  }
)
