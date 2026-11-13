{
  pkgs,
  src,
}:
let
  npmDepsHash = "sha256-gZafWazH5BL0Od9lMWSU2mWyyhJKhEBBcNnxuo53T9g=";

  download-basemap = pkgs.writeShellApplication {
    name = "download-basemap";
    runtimeInputs = [
      pkgs.pmtiles
      pkgs.curl
      pkgs.jq
    ];
    text = ''
      OUT="''${1:-apps/web/public/world.pmtiles}"
      MAXZOOM="''${2:-6}"

      BUILD="''${3:-}"
      if [ -z "$BUILD" ]; then
        BUILD="$(curl -fsSL https://build-metadata.protomaps.dev/builds.json \
          | jq -r 'sort_by(.uploaded) | .[-1].key' | sed 's/\.pmtiles$//')"
      fi
      if [ -z "$BUILD" ] || [ "$BUILD" = "null" ]; then
        echo "Could not resolve a Protomaps build date" >&2
        exit 1
      fi

      URL="https://build.protomaps.com/''${BUILD}.pmtiles"
      mkdir -p "$(dirname "$OUT")"
      echo "Extracting $URL (maxzoom=$MAXZOOM) -> $OUT"
      pmtiles extract "$URL" "$OUT" --maxzoom="$MAXZOOM"
      echo "Done: $OUT"
    '';
  };

  api = pkgs.buildNpmPackage {
    pname = "chakana-api";
    version = "0.1.0";
    inherit src npmDepsHash;

    nativeBuildInputs = [ pkgs.nodejs_24 ];

    buildPhase = ''
      runHook preBuild
      npm run build --workspace @chakana/api
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      mkdir -p $out/lib/chakana-api $out/bin
      cp -r apps/api/dist $out/lib/chakana-api/dist
      cp apps/api/package.json $out/lib/chakana-api/package.json
      cp apps/web/public/config.json $out/lib/chakana-api/config.json
      cp -r node_modules $out/lib/chakana-api/node_modules
      rm -rf $out/lib/chakana-api/node_modules/@chakana
      makeWrapper ${pkgs.nodejs_24}/bin/node $out/bin/chakana-api \
        --add-flags "$out/lib/chakana-api/dist/index.js" \
        --set NODE_PATH "$out/lib/chakana-api/node_modules" \
        --prefix PATH : ${
          pkgs.lib.makeBinPath [
            pkgs.wireguard-tools
            pkgs.iproute2
          ]
        }
      runHook postInstall
    '';

    dontNpmBuild = true;
  };

  web = pkgs.buildNpmPackage {
    pname = "chakana-web";
    version = "0.1.0";
    inherit src npmDepsHash;

    nativeBuildInputs = [ pkgs.nodejs_24 ];

    buildPhase = ''
      runHook preBuild
      npm run build --workspace @chakana/web
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      mkdir -p $out
      cp -r apps/web/dist/. $out/
      runHook postInstall
    '';

    dontNpmBuild = true;
  };
in
{
  inherit api web download-basemap;
}
