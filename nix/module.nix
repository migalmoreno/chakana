{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkIf
    mkOption
    optionalString
    types
    ;

  cfg = config.services.chakana;

  webRoot = pkgs.runCommand "chakana-web-root" { } ''
    mkdir -p $out
    cp -r ${cfg.webPackage}/. $out/
    chmod -R u+w $out
    ${optionalString (cfg.basemapFile != null) ''
      ln -sfn ${cfg.basemapFile} $out/world.pmtiles
    ''}
    ${optionalString (cfg.configFile != null) ''
      ln -sfn ${cfg.configFile} $out/config.json
    ''}
  '';

  webNginxConf = pkgs.writeText "chakana-nginx.conf" ''
    daemon off;
    pid /run/chakana-nginx/nginx.pid;
    error_log stderr;
    events { }
    http {
      include ${pkgs.nginx}/conf/mime.types;
      default_type application/octet-stream;
      access_log off;
      error_log stderr;
      server {
        listen ${cfg.web.address}:${toString cfg.web.port};
        server_name _;

        root ${webRoot};
        index index.html;

        location /api/ {
          proxy_pass http://${cfg.api.address}:${toString cfg.api.port}/api/;
          proxy_http_version 1.1;
          proxy_set_header Host $host;
          proxy_set_header X-Real-IP $remote_addr;
          proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
          proxy_set_header X-Forwarded-Proto $scheme;
        }

        location = /config.json {
          add_header Cache-Control "no-store";
        }

        location / {
          try_files $uri $uri/ /index.html;
        }
      }
    }
  '';

  apiConfig =
    if cfg.configFile != null then
      "${cfg.configFile}"
    else
      "${cfg.apiPackage}/lib/chakana-api/config.json";
in
{
  options.services.chakana = {
    enable = mkEnableOption "Chakana, a self-hosted map-driven orchestration tool";

    apiPackage = mkOption {
      type = types.package;
      description = "The Chakana API package (from this flake's `packages.api`).";
    };

    webPackage = mkOption {
      type = types.package;
      description = "The Chakana web package (from this flake's `packages.web`).";
    };

    user = mkOption {
      type = types.str;
      default = "chakana";
      description = "User account under which the API runs.";
    };

    group = mkOption {
      type = types.str;
      default = "chakana";
      description = "Group under which the API runs.";
    };

    dataDir = mkOption {
      type = types.path;
      default = "/var/lib/chakana";
      description = "Directory used for mutable state.";
    };

    configFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      description = ''
        Path to a `config.json` read by the API (via `CHAKANA_CONFIG`). When
        unset the API's built-in defaults are used and also served by the web
        frontend. The file is added to the Nix store, so do not store secrets in
        it.

        When set, its `server.port` must match
        {option}`services.chakana.api.port` and its `server.host` must match
        {option}`services.chakana.api.address` so the frontend can reach the
        API.
      '';
    };

    basemapFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      description = ''
        Path to a Protomaps `world.pmtiles` archive served by the web frontend
        as `/world.pmtiles`. Fetch one with `nix run .#download-basemap`.
      '';
    };

    api = {
      address = mkOption {
        type = types.str;
        default = "127.0.0.1";
        description = "Address the API listens on.";
      };

      port = mkOption {
        type = types.port;
        default = 8080;
        description = "Port the API listens on.";
      };
    };

    web = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Serve the compiled web frontend as static files with nginx.";
      };

      address = mkOption {
        type = types.str;
        default = "0.0.0.0";
        description = "Address the frontend listens on.";
      };

      port = mkOption {
        type = types.port;
        default = 80;
        description = "Port the frontend listens on.";
      };

      openFirewall = mkOption {
        type = types.bool;
        default = false;
        description = "Open the frontend port in the firewall.";
      };
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion =
          cfg.configFile == null
          ||
            (((builtins.fromJSON (builtins.readFile cfg.configFile)).server or { }).port or cfg.api.port)
            == cfg.api.port;
        message = "services.chakana: configFile server.port must match services.chakana.api.port";
      }
    ];

    users.users.${cfg.user} = {
      isSystemUser = true;
      group = cfg.group;
      home = cfg.dataDir;
    };
    users.groups.${cfg.group} = { };

    networking.firewall = mkIf cfg.web.openFirewall {
      allowedTCPPorts = [ cfg.web.port ];
    };

    systemd.services.chakana-api = {
      description = "Chakana API";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];
      environment.CHAKANA_CONFIG = apiConfig;
      serviceConfig = {
        ExecStart = "${lib.getExe' cfg.apiPackage "chakana-api"}";
        User = cfg.user;
        Group = cfg.group;
        StateDirectory = "chakana";
        StateDirectoryMode = "0750";
        WorkingDirectory = cfg.dataDir;
        Restart = "on-failure";
        AmbientCapabilities = [ "CAP_NET_ADMIN" ];
        CapabilityBoundingSet = [ "CAP_NET_ADMIN" ];
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        ReadWritePaths = [ cfg.dataDir ];
      };
    };

    systemd.services.chakana-web = mkIf cfg.web.enable {
      description = "Chakana web frontend";
      wantedBy = [ "multi-user.target" ];
      after = [
        "network.target"
        "chakana-api.service"
      ];
      serviceConfig = {
        ExecStart = "${lib.getExe pkgs.nginx} -e stderr -c ${webNginxConf}";
        User = cfg.user;
        Group = cfg.group;
        RuntimeDirectory = "chakana-nginx";
        RuntimeDirectoryMode = "0700";
        Restart = "on-failure";
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
      };
    };
  };

  meta.maintainers = [ ];
}
