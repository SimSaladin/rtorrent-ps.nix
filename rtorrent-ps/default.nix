{ self
, lib ? self.lib
, rtorrentVersions ? self.rtorrentVersions
}:

let
  source = rec {
    version = "1.1-71-g${lib.sources.shortRev rev}"; #gee296b1";
    rev = "ee296b11fb3d609dfdba97ded57f89782f18e4ad";
    hash = "sha256-DUPZ1oUqtWxJYO6z1rmcVSeutpTX5W9jhhdinN4wK5E=";
  };

  build = _: n: rtorrent:
    let
      name =
        let r = lib.match "rtorrent_(.+)" n; in
        if isNull r then n else "rtorrentPS_${lib.head r}";
      value = self.callPackage ./package.nix {
        inherit (source) version rev hash;
        inherit rtorrent;
      };
    in
    lib.nameValuePair name value;
in

lib.makeExtensible (
  versions:
  lib.recurseIntoAttrs (
    lib.mapAttrs' (build versions) (lib.filterAttrs (_: lib.isDerivation) rtorrentVersions) // { }
  )
)
