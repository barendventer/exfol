{
  description = "Exfol: inspectable relations, symbolic constraints, and a Haskell development shell";

  # Immutable revision, with verified input metadata in flake.lock.
  # Regenerate the lock file with Nix when changing this pin.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/0dc498bfe49baeb18b0f9891e800b53bb2603193";
  inputs.ghc-wasm-meta = {
    url = "github:haskell-wasm/ghc-wasm-meta/8079eb96bbc63823d99ad8acaff0765532625474";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { self, nixpkgs, ghc-wasm-meta }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
      environment = system:
        let
          # VS Code's distribution is unfree; this is scoped to this package set.
          pkgs = import nixpkgs { inherit system; config.allowUnfree = true; };
          haskell = pkgs.haskellPackages;
          package = pkgs.haskell.lib.overrideCabal
            (haskell.callCabal2nix "exfol" self { }) (_: {
              # Nix invokes Setup directly rather than cabal v2-test, which
              # normally puts internal build tools on PATH for test suites.
              preCheck = ''
                export EXFOL_TEST_EXECUTABLE="$PWD/dist/build/exfol/exfol"
                export PATH="$PWD/dist/build/exfol-next:$PATH"
              '';
            });
          codex = import ./nix/codex-extension.nix { inherit pkgs system; };
          exfolSyntax = pkgs.vscode-utils.buildVscodeExtension {
            pname = "exfol-local-exfol";
            version = "0.1.0";
            vscodeExtPublisher = "exfol-local";
            vscodeExtName = "exfol";
            vscodeExtUniqueId = "exfol-local.exfol";
            src = ./editor/exfol;
            dontUnpack = true;
            installPhase = ''
              runHook preInstall
              mkdir -p "$out/$installPrefix"
              cp -r "$src"/. "$out/$installPrefix/"
              runHook postInstall
            '';
          };
          highlightingCheck = pkgs.runCommand "exfol-highlighting-check" {
            nativeBuildInputs = [ pkgs.nodejs ];
          } ''
            cd ${self}
            node test/editor/highlighting.cjs "${pkgs.vscode}/${
              if pkgs.stdenv.isDarwin then
                "Applications/Visual Studio Code.app/Contents/Resources/app/node_modules"
              else "lib/vscode/resources/app/node_modules"
            }"
            touch "$out"
          '';
          desktopRuntime = pkgs.stdenvNoCC.mkDerivation {
            pname = "exfol-desktop-runtime";
            version = "0.1.0";
            dontUnpack = true;
            nativeBuildInputs = [ pkgs.wrapGAppsHook4 pkgs.gobject-introspection ];
            buildInputs = [ pkgs.gtk4 pkgs.libadwaita pkgs.gtksourceview5 ];
            installPhase = ''
              mkdir -p "$out/bin"
              cat > "$out/bin/exfol-desktop-python" <<EOF
              #!${pkgs.runtimeShell}
              exec ${pkgs.python3.withPackages (ps: [ ps.pygobject3 ])}/bin/python3 "\$@"
              EOF
              chmod +x "$out/bin/exfol-desktop-python"
            '';
          };
          editor = pkgs.vscode-with-extensions.override {
            vscodeExtensions = [
              pkgs.vscode-extensions.haskell.haskell
              pkgs.vscode-extensions.justusadam.language-haskell
              pkgs.vscode-extensions.jnoortheen.nix-ide
              codex
              exfolSyntax
            ];
          };
        in { inherit pkgs haskell package editor exfolSyntax highlightingCheck desktopRuntime; };
    in {
      packages = forAllSystems (system:
        let env = environment system;
        in {
          default = env.package;
          # Artifact packaging is separate from the test job. Required failing
          # acceptance suites still run and fail visibly in CI.
          native-cli = env.pkgs.haskell.lib.justStaticExecutables
            (env.pkgs.haskell.lib.dontCheck env.package);
          editor = env.editor;
          highlighting = env.highlightingCheck;
          syntax-extension = env.exfolSyntax;
          browser-toolchain = ghc-wasm-meta.packages.${system}.all_9_10;
        } // env.pkgs.lib.optionalAttrs env.pkgs.stdenv.isLinux {
          desktop-runtime = env.desktopRuntime;
          desktop-test-tools = env.pkgs.buildEnv {
            name = "exfol-desktop-test-tools";
            paths = [ env.desktopRuntime env.pkgs.xvfb-run env.pkgs.dbus
              (env.pkgs.writeShellScriptBin "exfol-desktop-test" ''
                exec ${env.pkgs.dbus}/bin/dbus-run-session \
                  --config-file=${env.pkgs.writeText "exfol-test-session.conf" ''
                    <busconfig>
                      <type>session</type><listen>unix:tmpdir=/tmp</listen><auth>EXTERNAL</auth>
                      <policy context="default">
                        <allow send_destination="*"/><allow receive_sender="*"/><allow own="*"/>
                      </policy>
                    </busconfig>
                  ''} -- \
                  ${env.pkgs.xvfb-run}/bin/xvfb-run -a -s '-screen 0 1280x1024x24' \
                  env GDK_BACKEND=x11 GSK_RENDERER=cairo GTK_A11Y=none GSETTINGS_BACKEND=memory \
                    GIO_USE_VFS=local GIO_USE_PROXY_RESOLVER=dummy GTK_USE_PORTAL=0 \
                  ${env.desktopRuntime}/bin/exfol-desktop-python "$@"
              '')
            ];
          };
          flatpak-tools = env.pkgs.buildEnv {
            name = "exfol-flatpak-tools";
            paths = [ env.pkgs.python3 env.pkgs.patchelf env.pkgs.glibc.bin env.pkgs.librsvg ];
          };
        });

      checks = forAllSystems (system:
        let env = environment system;
        in {
          core-and-documentation = env.package;
          editor = env.editor;
          highlighting = env.highlightingCheck;
        });

      devShells = forAllSystems (system:
        let env = environment system;
        in {
          runner = env.pkgs.mkShell {
            packages = [ env.pkgs.python3 env.pkgs.gh env.pkgs.podman
              env.pkgs.coreutils ];
          };
          ci = env.haskell.shellFor {
            packages = _: [ env.package ];
            EXFOL_DEV_SHELL = "1";
            nativeBuildInputs = [ env.haskell.cabal-install env.haskell.doctest
              env.pkgs.coreutils env.pkgs.python3 env.pkgs.pkg-config
              env.pkgs.git env.pkgs.xz env.pkgs.nodejs
              env.pkgs.actionlint env.pkgs.shellcheck ];
            withHoogle = false;
          };
          default = env.haskell.shellFor {
            # Include optional test dependencies in the shell without enabling
            # randomized sampling in ordinary package checks.
            packages = _: [ (env.pkgs.haskell.lib.enableCabalFlag env.package "randomized-tests") ];
            EXFOL_DEV_SHELL = "1";
            nativeBuildInputs = [
              env.haskell.cabal-install
              env.haskell.haskell-language-server
              env.haskell.doctest
              env.pkgs.coreutils
              env.pkgs.python3
              env.pkgs.pkg-config
              env.pkgs.git
              env.pkgs.nil
              env.pkgs.nixfmt-rfc-style
              env.editor
            ] ++ env.pkgs.lib.optionals env.pkgs.stdenv.isLinux [ env.pkgs.systemd ];
            withHoogle = true;
          };
        });
    };
}
