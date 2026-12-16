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

# Hyprshell 4.11 from upstream's development branch, pinned to a commit that
# includes the click-to-focus and workspace-address fixes (H3rmt/hyprshell
# #545, #548). 4.11 carries the live window previews; nixpkgs' 4.10.x has
# icon tiles only. Frozen in dotman's registry until a 4.11 tag includes
# both fixes.
let
  version = (lib.importTOML "${hyprshellSource}/Cargo.toml").package.version;
in
rustPlatform.buildRustPackage {
  pname = "hyprshell";
  inherit version;
  src = hyprshellSource;

  cargoHash = "sha256-+m/xhTBRTYIjdRxLyfPJhPkNm5QLjmbrYQRPSAI6k1s=";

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
    description = "Hyprland window switcher and launcher with live previews (4.11 development branch)";
    homepage = "https://github.com/h3rmt/hyprshell";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
