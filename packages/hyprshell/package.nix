{
  lib,
  rustPlatform,
  hyprshellSource,
  dbus,
  desktop-file-utils,
  gtk4,
  gtk4-layer-shell,
  libadwaita,
  libgbm,
  libnotify,
  pkg-config,
  wrapGAppsHook4,
}:

# Hyprshell 4.11 alpha from its release tag, with the click-to-focus and
# workspace-address fixes as patches. The alpha carries the live window
# previews; nixpkgs' 4.10.x has icon tiles only. Both fixes are merged
# upstream (H3rmt/hyprshell #545, #548) into the `hyprshell` branch, but the
# alpha.2 tag was cut from `hyprshell-toml-edit-rewrite`, and `hyprshell`
# lacks its config changes (`live_preview`), so pinning that branch breaks
# the config. Frozen in dotman's registry until a 4.11 tag has both fixes.
let
  version = (lib.importTOML "${hyprshellSource}/Cargo.toml").package.version;
in
rustPlatform.buildRustPackage {
  pname = "hyprshell";
  inherit version;
  src = hyprshellSource;

  patches = [
    ./patches/switch-click.patch
    # Hyprland 0.57's movewindowv2/workspace events carry workspace
    # addresses ("1A"), not numeric ids; the vendored parser aborted the
    # event listener on them, so a Hyprland config reload wiped the
    # Alt+Tab binds with nothing left to re-register them.
    ./patches/workspace-address.patch
  ];

  cargoHash = "sha256-1DJVzEClCzL1+i0/3QwzRxu7ATmmyPnF0OjwnmdnQyU=";

  nativeBuildInputs = [
    desktop-file-utils
    pkg-config
    wrapGAppsHook4
  ];
  buildInputs = [
    dbus
    gtk4
    gtk4-layer-shell
    libadwaita
    libgbm
    libnotify
  ];

  postInstall = ''
    install -Dm644 packaging/hyprshell-settings.desktop $out/share/applications/hyprshell-settings.desktop
    install -Dm644 packaging/hyprshell-settings.png $out/share/pixmaps/hyprshell-settings.png
    mkdir -p $out/share/hyprshell
    cp -r packaging/share/. $out/share/hyprshell/
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    $out/bin/hyprshell --version | grep -F "${version}" >/dev/null
    runHook postInstallCheck
  '';

  meta = {
    mainProgram = "hyprshell";
    description = "Hyprland window switcher and launcher with live previews (4.11 alpha, click-to-focus)";
    homepage = "https://github.com/h3rmt/hyprshell";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
