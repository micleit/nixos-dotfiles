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
    # ../../modules/systems/linux/ollama.nix
    ../../modules/systems/server/landing-page.nix
    ../../modules/systems/server/cloudflare-tunnel.nix
    ../../modules/systems/server/immich.nix
    ../../modules/systems/server/samba.nix
    ../../modules/systems/server/navidrome.nix
    ../../modules/systems/server/vaultwarden.nix
    ../../modules/systems/server/filebrowser.nix
    ../../modules/systems/server/nixflix.nix
    ../../modules/systems/server/pia-vpn.nix
    ../../modules/systems/server/slskd.nix
    ../../modules/systems/server/music-sync.nix
    ../../modules/systems/server/zennotes.nix
    ../../modules/systems/server/learnharness.nix
    inputs.self.nixosModules.substack-rss
  ];

  # ============================================================================
  # BOOT & KERNEL
  # ============================================================================
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.supportedFilesystems = [ "fuse" ];
  boot.kernelModules = [ "snd_hda_intel" ];
  boot.kernelParams = [
    "pcie_aspm=off"
    "nvme_core.default_ps_max_latency_us=0"
    "intel_idle.max_cstate=1"
    "processor.max_cstate=1"
  ];
  hardware.enableAllFirmware = true;

  # Hardware watchdog: auto-reboots machine if kernel or systemd hangs
  systemd.settings.Manager = {
    RuntimeWatchdogSec = "30s";
    RebootWatchdogSec = "10min";
  };

  # ============================================================================
  # NETWORKING & SERVICES
  # ============================================================================
  networking.hostName = "new-optiplex";
  networking.useDHCP = false;
  networking.networkmanager.enable = true;
  networking.resolvconf.enable = true;
  networking.firewall.trustedInterfaces = [ "tailscale0" ];
  networking.firewall.allowedTCPPorts = [
    8096
    8282
  ];
  networking.nameservers = [
    "1.1.1.1"
    "8.8.8.8"
  ];

  # Intel I219-V hardware hang mitigation: disable TSO, GSO, GRO offloads
  systemd.services.e1000e-fix = {
    description = "Disable e1000e offloads to prevent I219-V hardware hang";
    after = [ "network.target" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.ethtool}/bin/ethtool -K eno1 tso off gso off gro off";
      RemainAfterExit = true;
    };
  };

  # Prevent server from sleeping or suspending
  systemd.targets.sleep.enable = false;
  systemd.targets.suspend.enable = false;
  systemd.targets.hibernate.enable = false;
  systemd.targets.hybrid-sleep.enable = false;

  services.logind.settings.Login = {
    HandleLidSwitch = "ignore";
    HandleSuspendKey = "ignore";
    HandleHibernateKey = "ignore";
    IdleAction = "ignore";
  };

  virtualisation.docker.enable = true;
  # Build this local image with tools/anki/Dockerfile in the RSVP Nano checkout.
  virtualisation.oci-containers.containers.rsvp-anki = {
    image = "rsvp-anki:25.9.4";
    pull = "never";
    user = "1000:100";
    environment.TZ = config.time.timeZone;
    ports = [ "127.0.0.1:8766:8766" ];
    volumes = [ "/var/lib/rsvp-anki:/data" ];
    extraOptions = [
      "--init"
      "--read-only"
      "--tmpfs=/tmp:rw,nosuid,nodev,size=256m"
      "--cap-drop=ALL"
      "--security-opt=no-new-privileges"
      "--shm-size=128m"
    ];
  };
  systemd.tmpfiles.rules = [ "d /var/lib/rsvp-anki 0700 mic users -" ];
  services.openssh.enable = true;
  services.tailscale.enable = true;

  # Sound
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  # Time & Locale
  time.timeZone = "America/New_York";
  services.timesyncd.enable = true;

  # Mounting / Storage Services
  services.devmon.enable = true;
  services.gvfs.enable = true;
  services.udisks2.enable = true;

  # rsync without sudo
  security.sudo.extraRules = [
    {
      users = [ "mic" ];
      commands = [
        {
          command = "/run/current-system/sw/bin/rsync";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];

  # ============================================================================
  # HEADLESS AUDIO FIXES
  # ============================================================================
  security.polkit.enable = true;
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id.indexOf("org.freedesktop.login1.") == 0 && subject.isInGroup("audio")) {
        return polkit.Result.YES;
      }
    });
  '';

  # Ensure PipeWire starts and stays running without a monitor/active session
  systemd.user.services.pipewire.wantedBy = [ "default.target" ];
  systemd.user.services.wireplumber.wantedBy = [ "default.target" ];

  # ============================================================================
  # GRAPHICS & NVIDIA
  # ============================================================================
  services.xserver.videoDrivers = [ "nvidia" ];

  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };

  hardware.nvidia = {
    modesetting.enable = true;
    open = false;
    nvidiaSettings = false;
    package = config.boot.kernelPackages.nvidiaPackages.stable;
  };

  # ============================================================================
  # USER & SECURITY
  # ============================================================================
  users.users.mic = {
    isNormalUser = true;
    extraGroups = [
      "wheel"
      "uinput"
      "storage"
      "video"
      "optical"
      "cdrom"
      "audio"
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

  programs.zsh.enable = true;

  # ============================================================================
  # ESSENTIAL SYSTEM PACKAGES
  # ============================================================================
  environment.systemPackages = with pkgs; [
    vim
    wget
    git
    unzip
    curl
    ffmpeg
    btop
    nvtopPackages.nvidia
    pciutils
    usbutils
    alsa-utils
    (mpv-unwrapped.override { cddaSupport = true; })
  ];

  # ============================================================================
  # NIX SETTINGS
  # ============================================================================
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  nixpkgs.config.allowUnfree = true;
  # nixpkgs.config.permittedInsecurePackages = [
  #   "electron-39.8.10"
  # ];

  services.substack-rss = {
    enable = true;
    telegramBotTokenFile = "/var/secrets/telegram-substack-bot.env";
    baseUrl = "https://substack.micleit.me";
  };

  system.stateVersion = "26.05";
}
