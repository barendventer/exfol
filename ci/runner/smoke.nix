# Tests a real local Nix build, not just the client binary. No network required.
derivation {
  name = "exfol-container-build-smoke";
  system = "x86_64-linux";
  builder = "/bin/bash";
  args = [ "-c" "printf 'container Nix build works\\n' > \"$out\"" ];
}
