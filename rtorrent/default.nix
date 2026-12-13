{ lib ? self.lib
, self
, getLatest ? self.getLatest
, pkgs
, pkgsGeneric ? pkgs.pkgsGeneric
, lua5_4 ? pkgs.lua5_4
, lua5_5 ? pkgs.lua5_5
, libtorrentVersions ? self.libtorrentVersions
  #, rtorrentPSVersion ? self.rtorrent-ps.rtorrentPSVersion
}:

lib.makeExtensible (
  versions:
  lib.recurseIntoAttrs {

    latest = getLatest "latest|debug" versions;

    debug = versions.latest.override {
      enableDebug = true;
    };

    rtorrent_0_16_28 = (self.callPackage ./package.nix {
      version = "0.16.28";
      rev = "a0b6a396a76e773772f3d6875d72ece325fcb9bb";
      hash = "sha256-Q5c+J/2CxRPy+LTZQ17foJUEVBL/xz/dSye1s7ZXW8I=";
      #hash = "sha256-HEmMQMOAQLeXXjtE/47Jlw1M+MXpzzWod6u4OvJcD1w=";
      owner = "SimSaladin";
      libtorrent = libtorrentVersions.libtorrent_0_16_28;
      lua = lua5_5;
      inherit (pkgsGeneric) stdenv;
      #inherit rtorrentPSVersion;
    }).overrideAttrs {
      #doCheck = false;
      #src = /home/sim/_/rtorrent;
    };

    rtorrent_0_16_28-prev = self.callPackage ./package.nix {
      version = "0.16.28";
      rev = "d37467a0c5d52e3d1e3dfb917c6946aa7753846b";
      hash = "sha256-W02uqpw0oGZkwAVWqC2+QosccekD/yJSkcdY7pjgYuE=";
      #hash = "sha256-UNuXN6QAKq87rJGwn9sx6PIhUaxavecVD2Q1OoFdWY4=";
      owner = "SimSaladin";
      libtorrent = libtorrentVersions.libtorrent_0_16_28;
      lua = lua5_4;
      inherit (pkgsGeneric) stdenv;
      #inherit rtorrentPSVersion;
    };

    rtorrent_0_16_27 = self.callPackage ./package.nix {
      version = "0.16.27";
      rev = "5444fad5fdd33018d4f8e3e06df2d3805f765ee0";
      hash = "sha256-YVRYMnORSv1AG6FooyhKWdB/t5nqPhf7yDFmwd8IIr8=";
      #hash = "sha256-fyI9K9BDlh1O16DWKggyXBSpfqUc2D3o9XBcajOYyqc=";
      owner = "SimSaladin";
      libtorrent = libtorrentVersions.libtorrent_0_16_27;
      lua = lua5_4;
      inherit (pkgsGeneric) stdenv;
      #inherit rtorrentPSVersion;
    };
  }
)
