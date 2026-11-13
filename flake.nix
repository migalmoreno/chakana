{
  description = "Chakana — self-hosted, map-driven orchestration tool";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    systems.url = "github:nix-systems/default";
    flake-parts.url = "github:hercules-ci/flake-parts";
    process-compose-flake.url = "github:Platonic-Systems/process-compose-flake";
  };

  outputs =
    inputs:
    inputs.flake-parts.lib.mkFlake { inherit inputs; } (
      { self, ... }:
      {
        systems = import inputs.systems;
        imports = [ inputs.process-compose-flake.flakeModule ];

        flake.nixosModules.default =
          {
            lib,
            pkgs,
            ...
          }:
          {
            imports = [ ./nix/module.nix ];
            services.chakana = {
              apiPackage = lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.api;
              webPackage = lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.web;
            };
          };

        perSystem =
          { config, pkgs, ... }:
          let
            chakana = import ./nix/packages.nix {
              inherit pkgs;
              src = ./.;
            };
          in
          {
            packages = {
              inherit (chakana) api web download-basemap;
            };
          }
          // import ./nix/dev.nix {
            inherit config pkgs inputs;
          };
      }
    );
}
