# Standalone counterpart of the root browser-toolchain output. Its lock is copied
# from the root so the published engine snapshot can be rebuilt independently.
{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/0dc498bfe49baeb18b0f9891e800b53bb2603193";
  inputs.ghc-wasm-meta = {
    url = "github:haskell-wasm/ghc-wasm-meta/8079eb96bbc63823d99ad8acaff0765532625474";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  outputs = { nixpkgs, ghc-wasm-meta, ... }: {
    packages = nixpkgs.lib.genAttrs
      [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ]
      (system: { default = ghc-wasm-meta.packages.${system}.all_9_10; });
  };
}
