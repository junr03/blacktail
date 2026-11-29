{
  description = "Nix configuration for Mac Clients";
  inputs = {
    blacktailUsername = {
      url = "path:./username-input";
      flake = false;
    };
    blacktailMacName = {
      url = "path:./mac-name-input";
      flake = false;
    };
    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";
    rex.url = "https://pkgs.superlogical.com/rex/nix/preview.tar.gz";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    darwin = {
      url = "github:LnL7/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    determinate.url = "https://flakehub.com/f/DeterminateSystems/determinate/3";
    nix-vscode-extensions = {
      url = "github:nix-community/nix-vscode-extensions";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-homebrew = {
      url = "github:zhaofengli-wip/nix-homebrew";
    };
    sillTap = {
      url = "github:Saffsanity/homebrew-sill";
      flake = false;
    };
    homebrew-bundle = {
      url = "github:homebrew/homebrew-bundle";
      flake = false;
    };
    homebrew-core = {
      url = "github:homebrew/homebrew-core";
      flake = false;
    };
    homebrew-cask = {
      url = "github:homebrew/homebrew-cask";
      flake = false;
    };
    homebrew-plaid-cli = {
      url = "github:plaid/homebrew-plaid-cli";
      flake = false;
    };
    gallatin = {
      url = "github:junr03/gallatin?rev=9dbd3b671cfd10a1749dd48da7abb5c4e9a784d4";
      flake = false;
    };
    gallatinRunners.url = "github:junr03/gallatin?dir=runners&rev=2088f64f7340670b76446388e141dc64c19a5913";
  };
  outputs =
    {
      blacktailUsername,
      blacktailMacName,
      darwin,
      determinate,
      gallatin,
      gallatinRunners,
      home-manager,
      homebrew-bundle,
      homebrew-cask,
      homebrew-core,
      homebrew-plaid-cli,
      nix-homebrew,
      nix-vscode-extensions,
      nixpkgs,
      rust-overlay,
      self,
      sillTap,
      ...
    }@inputs:
    let
      darwinSystems = [ "aarch64-darwin" ];
      usernameOverride = builtins.readFile (blacktailUsername + "/username");
      macNameOverride = builtins.readFile (blacktailMacName + "/name");
      baseHostProfiles =
        if builtins.pathExists ./private-config/default.nix then
          import ./private-config {
            lib = nixpkgs.lib;
            inherit usernameOverride;
          }
        else
          { };
      profileParents = {
        runner = "personal";
      };
      profileLineage =
        profile:
        [ profile ]
        ++ nixpkgs.lib.optionals (builtins.hasAttr profile profileParents) (
          profileLineage profileParents.${profile}
        );
      hostProfiles =
        nixpkgs.lib.mapAttrs
          (
            _: hostProfile:
            hostProfile
            // nixpkgs.lib.optionalAttrs (usernameOverride != "") {
              username = usernameOverride;
            }
          )
          (
            baseHostProfiles
            // nixpkgs.lib.optionalAttrs (baseHostProfiles ? personal) {
              runner = baseHostProfiles.personal;
            }
          );
      toolSystems = darwinSystems ++ [ "x86_64-linux" ];
      forAllToolSystems = f: nixpkgs.lib.genAttrs toolSystems f;
      devShell =
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default =
            with pkgs;
            mkShell {
              packages = [
                bashInteractive
                git
                nixfmt
                pre-commit
                shellcheck
              ];
            };
        };
      mkApp =
        scriptName: system:
        let
          app = nixpkgs.legacyPackages.${system}.writeShellApplication {
            name = scriptName;
            text = ''
              exec ${self}/apps/${scriptName} "$@"
            '';
          };
        in
        {
          type = "app";
          program = "${app}/bin/${scriptName}";
        };
      mkDarwinApps = system: {
        build = mkApp "build" system;
        build-switch = mkApp "build-switch" system;
        rollback = mkApp "rollback" system;
      };
      mkDarwinConfiguration =
        hostProfileName: hostProfile:
        darwin.lib.darwinSystem {
          system = "aarch64-darwin";
          specialArgs = inputs // {
            inherit hostProfile hostProfileName;
            inherit macNameOverride;
            hostProfileLineage = profileLineage hostProfileName;
          };
          modules = [
            {
              nixpkgs.overlays = [
                nix-vscode-extensions.overlays.default
                rust-overlay.overlays.default
              ];
            }
            determinate.darwinModules.default
            ./modules/host.nix
            home-manager.darwinModules.home-manager
            nix-homebrew.darwinModules.nix-homebrew
            {
              nix-homebrew = {
                user = hostProfile.username;
                enable = true;
                taps = {
                  "homebrew/homebrew-core" = homebrew-core;
                  "homebrew/homebrew-cask" = homebrew-cask;
                  "homebrew/homebrew-bundle" = homebrew-bundle;
                  "plaid/homebrew-plaid-cli" = homebrew-plaid-cli;
                  "junr03/homebrew-blacktail" = self.outPath;
                  "saffsanity/homebrew-sill" = sillTap;
                };
                mutableTaps = false;
              };
            }
          ];
        };
      darwinConfigurations = nixpkgs.lib.mapAttrs mkDarwinConfiguration hostProfiles;
    in
    {
      inherit darwinConfigurations;

      apps = nixpkgs.lib.genAttrs darwinSystems mkDarwinApps;
      checks = nixpkgs.lib.genAttrs darwinSystems (
        system:
        {
          profile-packages = import ./tests/profile-packages.nix {
            inherit (nixpkgs) lib;
            pkgs = nixpkgs.legacyPackages.${system};
          };
          npm = import ./tests/npm.nix {
            inherit home-manager;
            pkgs = nixpkgs.legacyPackages.${system};
          };
          runner-module = import ./tests/runner-module.nix {
            inherit gallatinRunners;
            inherit (nixpkgs) lib;
            pkgs = nixpkgs.legacyPackages.${system};
          };
          skills = import ./tests/skills.nix {
            inherit gallatin home-manager;
            inherit (nixpkgs) lib;
            pkgs = nixpkgs.legacyPackages.${system};
          };
          codex = import ./tests/codex.nix {
            inherit gallatin home-manager;
            pkgs = nixpkgs.legacyPackages.${system};
          };
          editor = import ./tests/editor.nix {
            inherit gallatin home-manager;
            pkgs = nixpkgs.legacyPackages.${system};
            rex = inputs.rex;
          };
          lazyvim = import "${gallatin}/neovim/tests" {
            inherit (nixpkgs) lib;
            pkgs = nixpkgs.legacyPackages.${system};
          };
        }
        // nixpkgs.lib.mapAttrs (_: configuration: configuration.system) darwinConfigurations
      );
      devShells = forAllToolSystems devShell;
      formatter = forAllToolSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);
    };
}
