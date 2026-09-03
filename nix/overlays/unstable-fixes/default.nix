# Temporary overrides for upstream-broken packages in nixpkgs-unstable.
#
# Applied only to the unstable package set (see the `unstablePkgs` import in
# flake.nix). Each entry should be removed once the corresponding fix lands in
# nixpkgs-unstable and the lock is bumped past it.
final: prev: {
  # app2unit 1.4.2 fails in buildPhase (`scdoc < app2unit.1.scd`) with:
  #   Error at 70:17: Cannot nest inline formatting (began with _ at 69:43)
  # The manpage source has unbalanced `_..._` underline markup that scdoc
  # >= 1.11.4 rejects. Fixed upstream in app2unit v1.4.3.
  # Bump mirrors nixpkgs PR #548360 (maintainer-approved, not yet merged):
  #   https://github.com/NixOS/nixpkgs/pull/548360
  # Remove once that PR lands in nixpkgs-unstable and flake.lock is updated.
  app2unit = prev.app2unit.overrideAttrs (_: {
    version = "1.4.4";
    src = final.fetchFromGitHub {
      owner = "Vladimir-csp";
      repo = "app2unit";
      tag = "v1.4.4";
      sha256 = "sha256-TIY+/9ekGub+10uyqXy5aYU+2NLysMtaQnD1PIjBCFA=";
    };
  });
}
