# Official Marketplace artifacts, pinned by version AND the SHA-256 of each VSIX.
# Nixpkgs at our revision does not package openai.chatgpt itself.
{ pkgs, system }:
let
  version = "26.51120.50957";
  artifacts = {
    x86_64-linux = {
      platform = "linux-x64";
      hash = "sha256-2INmNL5lCKbcIPjKmE3JC6tFkySbNkZNEZ97DGVJo3I=";
    };
    aarch64-linux = {
      platform = "linux-arm64";
      hash = "sha256-FTgPaiQzfnciamjFqFen5H+zI+yW/XnEyXWo07emc60=";
    };
    aarch64-darwin = {
      platform = "darwin-arm64";
      hash = "sha256-3KcV+D6X1y2vre6GO35spw9djOkbF1Hd4g5qUvZ6UqY=";
    };
  };
  artifact = artifacts.${system};
in
pkgs.vscode-utils.buildVscodeMarketplaceExtension {
  mktplcRef = { name = "chatgpt"; publisher = "openai"; inherit version; };
  vsix = pkgs.fetchurl {
    name = "openai-chatgpt-${version}-${artifact.platform}.vsix";
    url = "https://marketplace.visualstudio.com/_apis/public/gallery/publishers/openai/vsextensions/chatgpt/${version}/vspackage?targetPlatform=${artifact.platform}";
    inherit (artifact) hash;
  };
  # The pinned Marketplace responses are gzip-encoded ZIPs, despite the .vsix
  # filename. The hashes above cover those original response bytes. Normalize
  # the encoding before unzip, rather than changing the verified download.
  unpackPhase = ''
    runHook preUnpack
    if gzip -t "$src" 2>/dev/null; then
      gzip -dc "$src" > codex.vsix
    else
      cp "$src" codex.vsix
    fi
    unzip -q codex.vsix
    rm codex.vsix
    runHook postUnpack
  '';
  sourceRoot = "extension";
  # The extension includes native executables. Patch Linux dynamic loaders where
  # necessary rather than assuming the host has /lib64/ld-linux-x86-64.so.2.
  nativeBuildInputs = [ pkgs.gzip pkgs.unzip ]
    ++ pkgs.lib.optionals pkgs.stdenv.isLinux [ pkgs.autoPatchelfHook ];
  buildInputs = pkgs.lib.optionals pkgs.stdenv.isLinux [
    pkgs.stdenv.cc.cc.lib
    pkgs.openssl
    pkgs.zlib
  ];
  dontPatchELF = false;
}
