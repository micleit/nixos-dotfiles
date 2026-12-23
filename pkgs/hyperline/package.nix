{
  lib,
  stdenv,
  requireFile,
  autoPatchelfHook,
  makeDesktopItem,
  copyDesktopItems,
  libglvnd,
  wayland,
  libxkbcommon,
  libx11,
  libxcursor,
  libxfixes,
  libxrender,
  libxcb,
}:

stdenv.mkDerivation {
  pname = "hyperline";
  version = "0.2.172";

  src = requireFile {
    name = "hyperline-linux-amd64.tar.gz";
    sha256 = "1gxsvbqnpcgi9s4q7lja4mmfavfnbhcrfq1mi104cg937xxsyp4s";
    message = ''
      Please add hyperline-linux-amd64.tar.gz to the Nix store first:
        nix-store --add-fixed sha256 ~/Downloads/hyperline-linux-amd64.tar.gz
    '';
  };

  sourceRoot = ".";

  nativeBuildInputs = [
    autoPatchelfHook
    copyDesktopItems
  ];

  buildInputs = [
    libglvnd
    wayland
    libxkbcommon
    libx11
    libxcursor
    libxfixes
    libxrender
    libxcb
  ];

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 hyperline $out/bin/hyperline
    runHook postInstall
  '';

  desktopItems = [
    (makeDesktopItem {
      name = "hyperline";
      desktopName = "Hyperline";
      exec = "hyperline";
      comment = "Deadlock companion application";
      categories = [ "Game" ];
    })
  ];

  meta = with lib; {
    description = "Hyperline Deadlock companion application";
    platforms = [ "x86_64-linux" ];
    mainProgram = "hyperline";
  };
}
