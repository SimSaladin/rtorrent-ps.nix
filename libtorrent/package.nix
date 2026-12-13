{ lib
, fetchFromGitHub
, stdenv
, pkg-config
, autoreconfHook

, getVersionOf
, saveCommitInfo
, retrieveCommitInfo

, cppunit
, openssl
, libsigcxx_2_0
, zlib
, curl

, version ? null
, rev ? "v${version}"
, owner ? "rakshasa"
, hash ? null

, withPosixFallocate ? stdenv.hostPlatform.isLinux
, enableAligned ? true # https://github.com/rakshasa/rtorrent/issues/1237
, enableStatic ? false
, c-aresSupport ? true
}:

let
  curl' = curl.override { inherit c-aresSupport; };
in

# compiling with non-generic optimizations results in segfaults for some
  # reason.
assert stdenv.hostPlatform.isx86_64 -> stdenv.hostPlatform.gcc.arch or "x86-64" == "x86-64";

stdenv.mkDerivation (finalAttrs: {
  pname = "libtorrent";

  version = getVersionOf finalAttrs.finalPackage {
    inherit version;
    get-src-version = src: lib.pipe (src + "/configure.ac") [
      lib.fileContents
      (lib.match ".*AC_INIT...libtorrent..,..([0-9.]+).*")
      lib.head
    ];
  };

  src = fetchFromGitHub {
    repo = "libtorrent";
    inherit owner rev hash;
    leaveDotGit = true;
    postFetch = saveCommitInfo { };
  };

  passthru = retrieveCommitInfo finalAttrs.finalPackage;

  configureFlags = [ "--disable-dependency-tracking" ]
    ++ lib.optional withPosixFallocate "--with-posix-fallocate"
    ++ lib.optional enableAligned "--enable-aligned"
    ++ lib.optional enableStatic "--enable-static";

  buildInputs = [
    cppunit
    openssl
    libsigcxx_2_0
    zlib
  ]
  ++ lib.optional (lib.versionAtLeast finalAttrs.finalPackage.version "0.16") curl';

  nativeBuildInputs = [
    pkg-config
    autoreconfHook
  ];

  postAutoreconf = ''
    automake --add-missing
    autoconf
  '';

  enableParallelBuilding = true;
  doCheck = lib.versionAtLeast finalAttrs.finalPackage.version "0.16";
  doInstallCheck = lib.versionAtLeast finalAttrs.finalPackage.version "0.16";

  meta = {
    description = "A BitTorrent library written in C++ for *nix, with focus on high performance and good code";
    homepage = "https://github.com/rakshasa/libtorrent";
    license = lib.licenses.gpl2Plus;
  };
})
