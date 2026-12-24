{
  pkgs,
  ...
}:

{
  imports = [
    ../../modules/systems/darwin/omniwm.nix
    ../../modules/systems/darwin/skhd.nix
  ];

  # List packages installed in system profile. To search by name, run:
  # $ nix-env -qaP | grep wget
  environment.systemPackages = [
    pkgs.vim
    pkgs.git
    pkgs.qmk
    pkgs.gnumake
  ];

  system.primaryUser = "mic";
  nixpkgs.config.allowUnfree = true;

  # nix-darwin management of Nix is disabled for compatibility with Determinate
  nix.enable = false;

  # Create /etc/zshrc that loads the nix-darwin environment.
  programs.zsh.enable = true; # default shell on catalina

  # Manually source nix environment if nix.enable = false
  programs.zsh.shellInit = ''
    if [ -e /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh ]; then
      . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
    fi
  '';

  # Set System Version
  system.stateVersion = 4;

  # The platform the configuration will be used on.
  nixpkgs.system = "aarch64-darwin"; # Adjust to "x86_64-darwin" if intel

  users.users.mic.home = "/Users/mic";

  # SSH Configuration
  services.openssh.enable = true;
  users.users.mic.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKxCjlGFtiU6rrgryYhKmp0u6cbPhXPYm6IRkh9mSGL0 <comment>" # mbp
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIM2H3Qy26Y3JV0p5WhpR89pE4hi7tssLbL/BYm+RsKd2 mic@headless-m1" # headlessm1
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIArDsvxPAbb7S2XhflttHFnsv5Sfyb/Z1mZIf+1PGJdn mic@nixos-btw" # desktop
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILUGAfMHR2crHkfh6Wo73N0NW7w5VdBk476kEvF4QBxu mic@optiplex-server" # optiplex-server
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG5tnbYe9sVpb0rR30wYKQd3ntNxdG2O+eCb4Y74j3hJ mic@new-optiplex" # new-optiplex
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHgcQZ2TjpwiJAeeOUAywqpZ+xSxIYjeN7FBn0w59zHP mic@acer-nixos" # acer
  ];

  homebrew.enable = true;
  # Homebrew configuration (per-host customization)
  homebrew.taps = [
    "asmvik/formulae"
    "cormacrelf/tap"
    "y3owk1n/tap"
  ];
  homebrew.casks = [
    # "bitwarden" can't do browser integration without mac app store version.
    "anki"
    "brave-browser"
    "firefox"
    "font-sf-pro"
    "font-sf-mono"
    "sf-symbols"
    "font-hack-nerd-font"
    "colemak-dh"
    "antigravity-ide"
    "sol"
    "localsend"
    "openmtp"
    "tableau"
    "zennotes/tap/zennotes"
    "rstudio"
    "moonlight"
    "steipete/tap/codexbar"
    "android-commandlinetools"
  ];
  homebrew.brews = [
    "switchaudio-osx"
    "nowplaying-cli"
    "lua"
    "mole"
    "colima" # Docker daemon via lightweight VM
    "python@3.12"
    "node"
    "rclone"
    "r"
    "dark-notify"
  ];

  nixpkgs.config.permittedInsecurePackages = [
    "electron-41.10.6"
  ];

  # macOS System Settings
  system.defaults = {
    dock.autohide = true;
    finder.AppleShowAllExtensions = true;
    NSGlobalDomain.AppleInterfaceStyle = "Dark";
  };
}
