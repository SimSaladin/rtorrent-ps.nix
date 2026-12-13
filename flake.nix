{
  description = "rtorrent-ps";

  inputs = {
    # Default to the latest and greatest (most recent).
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # Except for certain parts that require some really old stuff, use this for
    # those.
    nixpkgs2111.url = "github:NixOS/nixpkgs/nixos-21.11";

    flake-utils-plus.url = "github:gytis-ivaskevicius/flake-utils-plus";

    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # XXX for testing only
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { self, flake-utils-plus, ... }@inputs:
    let
      inherit (inputs.nixpkgs) lib;
      inherit (flake-utils-plus.lib) mkFlake defaultSystems flattenTree;

      nixpkgs2111-config = {
        allowBroken = true;
        permittedInsecurePackages = [
          "python2.7-urllib3-1.26.2"
        ];
      };
    in
    mkFlake {
      inherit self inputs;
      supportedSystems = lib.subtractLists [ "x86_64-darwin" "aarch64-darwin" ] defaultSystems;

      #debug = true;

      channels.nixpkgs.overlaysBuilder = channels: [
        # XXX duplicated
        (_: _: { pkgs2111 = channels.nixpkgs2111; })
        self.overlays.default
      ];

      # Python: downgrade to unsupported Python 2 shit to make things work.
      # Pin python packages to stable (python 2 support is very broken in unstable currently)
      channels.nixpkgs2111.config = nixpkgs2111-config;

      outputsBuilder =
        channels:
        let
          pkgs = channels.nixpkgs;
          inherit (pkgs.stdenv.hostPlatform) system;
          inherit (self.checks.${system}) pre-commit-check;
        in
        {
          packages = flattenTree pkgs.rtorrentPS // {
            default = self.packages.${system}."rtorrent-ps/latest";
          };
          devShells.default = pkgs.mkShell {
            inherit (pre-commit-check) shellHook;
            buildInputs = pre-commit-check.enabledPackages;
          };
          legacyPackages = {
            inherit (pkgs) rtorrentPS;
          };

          checks = {
            pre-commit-check = inputs.git-hooks.lib.${system}.run {
              src = ./.;
              hooks = {
                #nixfmt.enable = true;
                deadnix.enable = true;
                nixpkgs-fmt.enable = true;
                beautysh.enable = true;
                shellcheck.enable = true;
              };
            };
          } // import ./tests {
            inherit self pkgs;
            inherit (inputs) home-manager;
          };

          formatter =
            let inherit (self.checks.${system}.pre-commit-check.config) package configFile; in
            pkgs.writeShellScriptBin "formatter" ''
              ${lib.getExe package} run --all-files --config ${configFile}
            '';
        };

      overlays = {

        default = lib.composeManyExtensions [
          self.overlays.python2
          self.overlays.pkgs-generic
          self.overlays.rtorrent-ps
        ];

        rtorrent-ps = final: _: {
          rtorrentPS = final.callPackage ./packages.nix { };
          rtorrent-ps = final.rtorrentPS.rtorrent-ps.latest;
        };

        python2 = _: prev: {
          pkgs2111 = import inputs.nixpkgs2111 {
            inherit (prev.stdenv.hostPlatform) system;
            config = nixpkgs2111-config;
          };
        };

        pkgs-generic = final: prev: {
          # C/C++: Force generic GCC to avoid segfaults with unstable features.
          pkgsGeneric =
            prev.pkgsGeneric or (
              let
                inherit (final.stdenv) hostPlatform;
                arch = hostPlatform.gcc.arch or "generic";
              in
              if arch == "generic" || (hostPlatform.isx86_64 && arch == "x86-64") then final
              else
                import final.path {
                  inherit (final) config overlays;
                  localSystem = if hostPlatform.isx86_64 then lib.systems.elaborate hostPlatform.system else hostPlatform;
                }
            );
        };
      };

      nixosModules.default = ./modules/nixos-module.nix;

      hmModules.default = ./modules/home-module.nix;
    };
}
