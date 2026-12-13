{ lib
, pkgs
, pkgs2111 ? pkgs.pkgs2111
,
}:

let
  inherit (pkgs2111) python2;# Must have sufficiently old sphinx
in

lib.recurseIntoAttrs (
  lib.makeScope pkgs.newScope (self: {
    inherit lib;

    # Get the package with the latest version of an attrset of derivations.
    getLatest = ignore: ps:
      lib.pipe ps [
        (lib.filterAttrs (k: v: isNull (lib.match ignore k) && lib.isDerivation v))
        lib.attrsToList
        (lib.sort (a: b:
          let x = lib.versions.compareVersions a.value.version b.value.version;
          in if x != 0 then x > 0 else
          let
            ac = a.value.passthru.sourceCommitDate or "";
            bc = b.value.passthru.sourceCommitDate or "";
          in
          lib.compare ac bc >= 0
        ))
        lib.head
        (lib.getAttr "value")
      ];

    getVersionOf = pkg:
      { version ? null
      , get-src-version ? _: null
      , suffix ? ""
      , showTimestamp ? null
      }:
      let
        # 2026-11-15T19:49:32Z -> 2026-11-15T1949
        commitDate =
          let r = lib.match "([-[:digit:]]+T[[:digit:]]+):([[:digit:]]+).*" (pkg.passthru.sourceCommitDate or ""); in
          if !isNull r then lib.join "" r else "";
        useTS = if !isNull showTimestamp then showTimestamp else !isNull rev-version;
        rev = pkg.src.rev or null;
        rev-version = let r = lib.match "v([0-9.]+)" rev; in if isNull r then null else lib.elemAt r 0;
        src-version = get-src-version pkg.src;
        final-version = if !isNull version then version else if !isNull rev-version then rev-version else src-version;
      in
      final-version
      + lib.optionalString (useTS && !isNull commitDate) "-${commitDate}"
      + lib.optionalString (!isNull rev && isNull rev-version) "-g${lib.sources.shortRev rev}"
      + suffix;

    saveCommitInfo = _: ''
      pushd $out
      git rev-parse HEAD 2>/dev/null >$out/COMMIT
      git show -s --pretty=format:%cI $(<./COMMIT) >$out/COMMIT_DATE
      find $out -name .git -print0 | xargs -0 rm -rf
      popd
    '';
    retrieveCommitInfo = pkg: {
      sourceCommitDate = lib.fileContents (pkg.src + "/COMMIT_DATE");
    };

    # callPackage so that missing python2 pkgs are taken from old pkgset,
    # while everything else is from the default pkgset.
    callOldPythonPackage = lib.callPackageWith (
      self
      // pkgs
      // python2.pkgs
      // {
        inherit python2;
      }
    );

    pyrobase = self.callOldPythonPackage ./pyrocore/pyrobase.nix { };

    ProxyTypes = self.callOldPythonPackage ./pyrocore/ProxyTypes.nix { };

    pyrocore = self.callOldPythonPackage ./pyrocore/pyrocore.nix { };

    rtorrent-ps = import ./rtorrent-ps { inherit self; };

    rtorrentVersions = import ./rtorrent { inherit pkgs self; };

    libtorrentVersions = import ./libtorrent { inherit pkgs self; };

    rtorrent-config = self.callPackage ./rtorrent-config { };

    rtorrent-magnet = self.callPackage ./rtorrent-magnet { };
  })
)
