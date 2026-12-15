{
  description = "nixOS";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    slippi.url = "github:lytedev/slippi-nix";
    slippi.inputs.nixpkgs.follows = "nixpkgs";
    noctalia = {
      url = "github:noctalia-dev/noctalia";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    darwin.url = "github:LnL7/nix-darwin";
    darwin.inputs.nixpkgs.follows = "nixpkgs";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    neomutt-gmail.url = "github:jevy/neomutt-for-gmail";
    nixflix.url = "github:kiriwalawren/nixflix";
    antigravity-nix.url = "github:jacopone/antigravity-nix";
    lan-mouse.url = "github:feschber/lan-mouse";
    learnharness = {
      url = "github:micleit/learnharness";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      home-manager,
      darwin,
      ...
    }:
    let
      overlays = [
        (final: prev: {
          wf-recorder = prev.wf-recorder.override { ffmpeg_8 = prev.ffmpeg_6-headless; };
          moonlight-qt = prev.moonlight-qt.override { ffmpeg = prev.ffmpeg_6; };
        })
      ];
      sharedModules = [
        { nixpkgs.overlays = overlays; }
        ./modules/common/ssh-keys.nix
        ./modules/common/nix-settings.nix
      ];
      linuxOverlays = [
        (final: prev: {
          lan-mouse = inputs.lan-mouse.packages.${prev.stdenv.hostPlatform.system}.default;
        })
      ];
      sharedLinuxModules = [
        { nixpkgs.overlays = linuxOverlays; }
        # Workaround for upstream nixpkgs ly.nix bug (finalConfig.tty missing in 39b5f66)
        (
          {
            config,
            lib,
            ...
          }:
          lib.mkIf config.services.displayManager.ly.enable {
            services.displayManager.ly.settings.tty = lib.mkDefault 1;
          }
        )
        ./modules/systems/linux/maintenance.nix
      ];
      sharedServerModules = [
        ./modules/common/server-base.nix
      ];
    in
    {
      packages =
        nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ]
          (
            system:
            let
              pkgs = nixpkgs.legacyPackages.${system};
            in
            {
              substack-rss = pkgs.callPackage ./pkgs/substack-rss/package.nix { };
              default = self.packages.${system}.substack-rss;
            }
          );

      nixosModules = {
        substack-rss = import ./modules/systems/server/substack-rss.nix;
      };

      nixosConfigurations.desktop-nixos = nixpkgs.lib.nixosSystem {
        specialArgs = { inherit inputs; };
        modules = [
          ./hosts/desktop-nixos/default.nix
          ./hosts/desktop-nixos/modules.nix
          home-manager.nixosModules.home-manager
        ]
        ++ sharedModules
        ++ sharedLinuxModules;
      };
      nixosConfigurations.latitude = nixpkgs.lib.nixosSystem {
        specialArgs = { inherit inputs; };
        modules = [
          ./hosts/latitude/default.nix
          ./hosts/latitude/modules.nix
          home-manager.nixosModules.home-manager
        ]
        ++ sharedModules
        ++ sharedLinuxModules;
      };

      nixosConfigurations.acer-nixos = nixpkgs.lib.nixosSystem {
        specialArgs = { inherit inputs; };
        modules = [
          ./hosts/acer-nixos/default.nix
          ./hosts/acer-nixos/modules.nix
          home-manager.nixosModules.home-manager
        ]
        ++ sharedModules
        ++ sharedLinuxModules;
      };

      nixosConfigurations.optiplex-server = nixpkgs.lib.nixosSystem {
        specialArgs = { inherit inputs; };
        modules = [
          ./hosts/optiplex-server/default.nix
          ./hosts/optiplex-server/modules.nix
          home-manager.nixosModules.home-manager
        ]
        ++ sharedModules
        ++ sharedLinuxModules
        ++ sharedServerModules;
      };

      nixosConfigurations.new-optiplex = nixpkgs.lib.nixosSystem {
        specialArgs = { inherit inputs; };
        modules = [
          ./hosts/new-optiplex/default.nix
          ./hosts/new-optiplex/modules.nix
          home-manager.nixosModules.home-manager
        ]
        ++ sharedModules
        ++ sharedLinuxModules
        ++ sharedServerModules;
      };

      nixosConfigurations.ipad-nixos = nixpkgs.lib.nixosSystem {
        specialArgs = { inherit inputs; };
        modules = [
          ./hosts/ipad-nixos/default.nix
          ./hosts/ipad-nixos/modules.nix
          home-manager.nixosModules.home-manager
        ]
        ++ sharedModules
        ++ sharedLinuxModules;
      };

      darwinConfigurations.mbp-m4 = darwin.lib.darwinSystem {
        specialArgs = { inherit inputs; };
        modules = [
          ./hosts/mbp-m4/default.nix
          ./hosts/mbp-m4/modules.nix
          home-manager.darwinModules.home-manager
        ]
        ++ sharedModules;
      };

      darwinConfigurations.headless-m1 = darwin.lib.darwinSystem {
        specialArgs = { inherit inputs; };
        modules = [
          ./hosts/headlessm1/default.nix
          ./hosts/headlessm1/modules.nix
          home-manager.darwinModules.home-manager
        ]
        ++ sharedModules;
      };
    };
}
