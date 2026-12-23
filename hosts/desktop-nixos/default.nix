{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
{
  imports = [
    ./hardware-configuration.nix
    # Other system-wide modules
  ];

  # ============================================================================
  # BOOT & KERNEL
  # ============================================================================
  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.consoleMode = "1";
  boot.loader.efi.canTouchEfiVariables = true;
  boot.supportedFilesystems = [ "fuse" ];
  boot.kernelModules = [ "ntsync" ];
  boot.kernel.sysctl = {
    "vm.page-cluster" = 0;
    "vm.swappiness" = 10;
    "vm.compaction_proactiveness" = 0;
  };

  # Silent Boot / Plymouth
  boot.consoleLogLevel = 0;
  boot.plymouth = {
    enable = true;
    theme = "breeze";
  };

  boot.kernelParams = [
    "quiet"
    "splash"
    "boot.shell_on_fail"
    "loglevel=3"
    "rd.systemd.show_status=false"
    "rd.udev.log_level=3"
    "udev.log_priority=3"
  ];

  # ============================================================================
  # NETWORKING & SERVICES
  # ============================================================================
  networking.hostName = "desktop-nixos";
  networking.networkmanager.enable = true;
  networking.nameservers = [
    "1.1.1.1"
    "8.8.8.8"
  ];

  services.openssh.enable = true;
  services.tailscale.enable = true;
  services.tuned.enable = true;
  services.upower.enable = true;

  # Docker
  virtualisation.docker.enable = true;

  # Time & Locale
  time.timeZone = "America/New_York";
  services.timesyncd.enable = true;

  # Mounting / Storage Services
  services.devmon.enable = true;
  services.gvfs.enable = true;
  services.udisks2.enable = true;
  zramSwap.enable = true;

  networking.firewall = {
    enable = true;
    allowedTCPPorts = [
      21115
      21116
      21117
      21118
      21119
    ];
    allowedUDPPorts = [ 21116 ];
  };

  # ============================================================================
  # KEYBOARD REMAPPING (Kanata)
  # ============================================================================
  services.kanata = {
    enable = true;
    keyboards.main = {
      config = ''
        (defsrc
          caps
        )

        (deflayer default
          (multi lctrl lshift lalt lmet)
        )
      '';
    };
  };
  hardware.keyboard.qmk.enable = true;

  systemd.services.kanata-main.serviceConfig = {
    User = "root";
    Group = "root";
  };

  services.crossmacro = {
    enable = true;
    users = [ "mic" ];
  };

  # ============================================================================
  # GRAPHICS & HYPRLAND (System Level)
  # ============================================================================
  services.sunshine = {
    enable = true;
    autoStart = true;
    capSysAdmin = false;
    openFirewall = true;
    package = (pkgs.sunshine.override { cudaSupport = true; }).overrideAttrs (old: {
      enableParallelBuilding = false;
      makeFlags = (old.makeFlags or [ ]) ++ [ "-j4" ];
    });
  };

  # Keep Sunshine running and auto-restart on any failure
  systemd.user.services.sunshine = {
    wantedBy = [ "graphical-session.target" ];
    environment = {
      LD_LIBRARY_PATH = "/run/opengl-driver/lib";
      LIBVA_DRIVER_NAME = "nvidia";
      GBM_BACKEND = "nvidia-drm";
      __GLX_VENDOR_LIBRARY_NAME = "nvidia";
      __EGL_VENDOR_LIBRARY_FILENAMES = "/run/opengl-driver/share/glvnd/egl_vendor.d/10_nvidia.json";
      CUDA_PATH = "/run/opengl-driver";
    };
    serviceConfig = {
      Restart = lib.mkForce "always";
      RestartSec = "5s";
    };
  };
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    settings.publish = {
      "disable-publishing" = false;
      disable-user-service-publishing = false;
      publish-addresses = true;
    };
  };
  services.xserver.videoDrivers = [ "nvidia" ];

  hardware.graphics = {
    enable = true;
    enable32Bit = true;
    extraPackages = with pkgs; [
      nvidia-vaapi-driver
    ];
  };

  hardware.nvidia = {
    modesetting.enable = true;
    open = false;
    nvidiaSettings = true;
    package = config.boot.kernelPackages.nvidiaPackages.latest;
    powerManagement.enable = true;
    powerManagement.finegrained = false;
  };

  programs.hyprland = {
    enable = true;
    xwayland.enable = true;
  };

  programs.niri = {
    enable = true;
  };

  xdg.portal = {
    enable = true;
    extraPortals = [
      pkgs.xdg-desktop-portal-gtk
      pkgs.xdg-desktop-portal-hyprland
      pkgs.xdg-desktop-portal-gnome
    ];
    config.common.default = "*";
  };

  # Display Manager
  services.displayManager.sddm.wayland.enable = true;
  services.displayManager.ly.enable = true;

  # ============================================================================
  # AUDIO (Pipewire)
  # ============================================================================
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  # ============================================================================
  # USER & SECURITY
  # ============================================================================
  users.users.mic = {
    isNormalUser = true;
    linger = true;
    extraGroups = [
      "wheel"
      "video"
      "render"
      "optical"
      "storage"
      "cdrom"
      "uinput"
      "input"
      "docker"
    ];
    shell = pkgs.zsh;
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKxCjlGFtiU6rrgryYhKmp0u6cbPhXPYm6IRkh9mSGL0 <comment>" # mbp
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIM2H3Qy26Y3JV0p5WhpR89pE4hi7tssLbL/BYm+RsKd2 mic@headless-m1" # headlessm1
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIArDsvxPAbb7S2XhflttHFnsv5Sfyb/Z1mZIf+1PGJdn mic@nixos-btw" # desktop
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILUGAfMHR2crHkfh6Wo73N0NW7w5VdBk476kEvF4QBxu mic@optiplex-server" # optiplex-server
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHgcQZ2TjpwiJAeeOUAywqpZ+xSxIYjeN7FBn0w59zHP mic@acer-nixos" # acer
    ];
  };

  programs.zsh.enable = true; # System level enable

  security.sudo.wheelNeedsPassword = false;
  security.sudo.extraConfig = "Defaults pwfeedback";
  security.polkit.enable = true;
  security.pam.services.login.enableGnomeKeyring = true;
  services.gnome.gnome-keyring.enable = true;

  # ============================================================================
  # ESSENTIAL SYSTEM PACKAGES
  # ============================================================================
  environment.systemPackages = with pkgs; [
    vim
    wget
    git
    librewolf
    adi1090x-plymouth-themes
    gcc
    gnumake
    curl
    mosh
    nvtopPackages.nvidia
    vulkan-tools
  ];
  programs.appimage = {
    enable = true;
    binfmt = true;
  };

  programs.nix-ld = {
    enable = true;
    libraries = with pkgs; [
      stdenv.cc.cc.lib
      zlib
      libglvnd
      wayland
      libxkbcommon
      libx11
      libxcursor
      libxfixes
      libxrender
      libxcb
    ];
  };

  environment.sessionVariables = {
    NIXOS_OZONE_WL = "1";
    LIBVA_DRIVER_NAME = "nvidia";
    __GLX_VENDOR_LIBRARY_NAME = "nvidia";
    NVD_BACKEND = "direct";
  };

  # ============================================================================
  # GAMING & FONTS (System Level support)
  # ============================================================================
  programs.steam = {
    enable = true;
    gamescopeSession.enable = true;
  };
  programs.gamemode = {
    enable = true;
    enableRenice = true;
    settings = {
      general = {
        renice = 10;
      };
      custom = {
        start = "${pkgs.tuned}/bin/tuned-adm profile latency-performance";
        end = "${pkgs.tuned}/bin/tuned-adm profile balanced";
      };
    };
  };
  programs.localsend.enable = true;

  # ============================================================================
  # NIX SETTINGS
  # ============================================================================
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  nixpkgs.config.allowUnfree = true;
  nixpkgs.config.permittedInsecurePackages = [
    "electron-39.8.10"
  ];

  system.stateVersion = "25.11";
}
