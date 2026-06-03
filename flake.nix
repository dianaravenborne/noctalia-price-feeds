{
  description = "noctalia-price-feeds — scrolling crypto ticker for the Noctalia top bar";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = nixpkgs.legacyPackages.${system};
        pluginId = "price-feeds";
      in {
        packages.default = pkgs.stdenvNoCC.mkDerivation {
          pname = "noctalia-price-feeds";
          version = "0.1.0";
          src = ./.;

          dontBuild = true;
          dontConfigure = true;

          installPhase = ''
            runHook preInstall
            mkdir -p "$out/share/noctalia-plugins/${pluginId}"
            cp -r \
              manifest.json \
              Main.qml \
              BarWidget.qml \
              Panel.qml \
              Settings.qml \
              README.md \
              LICENSE \
              "$out/share/noctalia-plugins/${pluginId}/"
            runHook postInstall
          '';

          meta = with pkgs.lib; {
            description = "Scrolling crypto price ticker (Noctalia top-bar plugin)";
            homepage = "https://github.com/dianaravenborne/noctalia-price-feeds";
            license = licenses.mit;
            platforms = platforms.linux;
          };
        };

        # `nix develop` shell for hacking on the QML directly. Includes
        # qmlformat from qt6 so you can run `qmlformat -i *.qml`.
        devShells.default = pkgs.mkShell {
          packages = [
            pkgs.qt6.qtdeclarative
            pkgs.curl
          ];
        };
      });
}
