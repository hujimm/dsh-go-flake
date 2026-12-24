{
  description = "DSH Go 桌面客户端（DeepSeek Harness 跨端伴侣）的 Nix Flake 打包";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      # 清单本身与架构无关，直接读取纯 JSON 以动态决定导出的系统列表。
      sourceData = builtins.fromJSON (builtins.readFile ./pkgs/sources.json);
      systems = nixpkgs.lib.unique (
        nixpkgs.lib.concatMap builtins.attrNames (builtins.attrValues sourceData.assets)
      );
      forAllSystems = nixpkgs.lib.genAttrs systems;
      hasAsset = kind: system: builtins.hasAttr system (sourceData.assets.${kind} or { });
    in
    {
      packages = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          p = self.overlays.default pkgs pkgs;
        in
        nixpkgs.lib.optionalAttrs (hasAsset "desktop" system) {
          inherit (p) dsh-go;
          default = p.dsh-go;
        }
      );

      overlays.default = final: _: {
        dsh-go = final.callPackage ./pkgs/desktop.nix { };
      };

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt);

      devShells = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default = pkgs.mkShell {
            packages = with pkgs; [
              nixd
              nixfmt
              statix
              deadnix
            ];
          };
        }
      );

      apps = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          update = {
            type = "app";
            program = nixpkgs.lib.getExe (
              pkgs.writeShellApplication {
                name = "dsh-go-update";
                runtimeInputs = with pkgs; [
                  python3
                  gh
                  git
                ];
                text = ''
                  for arg in "$@"; do
                    case "$arg" in
                      -h | --help) exec python3 ${./pkgs/update.py} "$@" ;;
                    esac
                  done

                  python3 ${./pkgs/update.py} "$@"
                  nix build .#dsh-go --no-link -L
                  nix flake check -L
                  git diff --stat
                  echo "确认无误后 git commit && git push"
                '';
              }
            );
          };
        }
      );

      checks = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          source = pkgs.callPackage ./pkgs/source.nix { };
        in
        import ./checks.nix {
          inherit
            pkgs
            self
            system
            nixpkgs
            source
            ;
        }
      );
    };
}
