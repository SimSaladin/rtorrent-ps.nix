{ self
, lib ? self.lib
, getLatest ? self.getLatest
, pkgs
, pkgsGeneric ? pkgs.pkgsGeneric
}:

lib.makeExtensible (
  versions:
  lib.recurseIntoAttrs {
    latest = getLatest "latest" versions;

    libtorrent_0_16_28 = self.callPackage ./package.nix {
      version = "0.16.28";
      hash = "sha256-bXnt0kWrfuLNagHvkK1/9Na/XmK3lxgCLjdLZCr+iIc=";
      inherit (pkgsGeneric) stdenv;
    };

    libtorrent_0_16_27 = self.callPackage ./package.nix {
      version = "0.16.27";
      hash = "sha256-gIDdNGQb3OqryRzmPQbQEVjtc59JHZlk4iqf/vt4UVE=";
      inherit (pkgsGeneric) stdenv;
    };
  }
)
