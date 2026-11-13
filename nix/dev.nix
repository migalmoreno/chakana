{
  config,
  pkgs,
  inputs,
}:
let
  runtimePackages = with pkgs; [
    bash
    coreutils
    nodejs_24
  ];
in
{
  devShells.default = pkgs.mkShell {
    packages = with pkgs; [
      nodejs_24
      pmtiles
      wireguard-tools
      iproute2
      jq
      curl
    ];
    shellHook = ''
      echo "Chakana dev shell"
      echo "  Node: $(node --version)"
      if [ ! -d node_modules ]; then
        echo ""
        echo "Installing npm dependencies..."
        npm install
      fi
      if [ ! -f apps/web/public/world.pmtiles ]; then
        echo ""
        echo "No basemap found. Run:  nix run .#download-basemap"
      fi
    '';
  };

  process-compose.default = {
    cli.environment.PC_DISABLE_TUI = true;
    cli.options.no-server = true;
    settings.processes = {
      api = {
        command = "${pkgs.nodejs_24}/bin/npm run dev:api";
        environment.PATH = pkgs.lib.makeBinPath runtimePackages;
        readiness_probe = {
          http_get = {
            host = "localhost";
            port = 8080;
            path = "/api/health";
          };
          initial_delay_seconds = 2;
          period_seconds = 3;
        };
      };

      web = {
        command = "${pkgs.nodejs_24}/bin/npm run dev:web";
        environment.PATH = pkgs.lib.makeBinPath runtimePackages;
        depends_on.api.condition = "process_healthy";
      };
    };
  };
}
