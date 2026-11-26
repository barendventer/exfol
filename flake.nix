{
  description = "Exfol: inspectable relations, symbolic constraints, and a Haskell development shell";

  # Immutable revision, not a moving branch. Generate flake.lock with
  # `nix flake lock` once Nix is available; no lock hash is fabricated here.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/0dc498bfe49baeb18b0f9891e800b53bb2603193";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
      environment = system:
        let
          # VS Code's distribution is unfree; this is scoped to this package set.
          pkgs = import nixpkgs { inherit system; config.allowUnfree = true; };
          haskell = pkgs.haskellPackages;
          package = haskell.callCabal2nix "exfol" self { };
          codex = import ./nix/codex-extension.nix { inherit pkgs system; };
          editor = pkgs.vscode-with-extensions.override {
            vscodeExtensions = [
              pkgs.vscode-extensions.haskell.haskell
              pkgs.vscode-extensions.justusadam.language-haskell
              pkgs.vscode-extensions.jnoortheen.nix-ide
              codex
            ];
          };
        in { inherit pkgs haskell package editor; };
    in {
      packages = forAllSystems (system:
        let env = environment system;
        in { default = env.package; editor = env.editor; });

      checks = forAllSystems (system:
        let env = environment system;
        in {
          core-and-documentation = env.package;
          editor = env.editor;
        });

      devShells = forAllSystems (system:
        let env = environment system;
        in {
          default = env.haskell.shellFor {
            packages = _: [ env.package ];
            EXFOL_DEV_SHELL = "1";
            nativeBuildInputs = [
              env.haskell.cabal-install
              env.haskell.haskell-language-server
              env.haskell.doctest
              env.pkgs.pkg-config
              env.pkgs.git
              env.pkgs.nil
              env.pkgs.nixfmt-rfc-style
              env.editor
            ];
            withHoogle = true;
          };
        });
    };
}
