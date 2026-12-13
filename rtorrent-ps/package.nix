{ lib
, fetchFromGitHub
, stdenv
, installShellFiles
, writeShellApplication
, makeWrapper
, lndir
, coreutils
, dnsutils
, curl
, lsof
, gzip
, findutils
, diffutils

, pyrocore
, rtorrent
, rtorrent-magnet
, rtorrent-config

, version
, rev
, hash

  # semi-hardcoded settings
, RT_HOME ? "$HOME/.rtorrent"
, RT_SOCKET ? "$RT_HOME/.scgi_local"
, RT_DOWNLOAD_PATH ? null
, PYRO_CONFIG_DIR ? "$RT_HOME/pyroscope"
, pyroscopeConfig ? "${pyrocore}/lib/pyroscope/config.ini"
, colorScheme ? "solarized-blue"
, initRc ? rtorrent-config.createRtorrentRC { }
}:

let
  binPath = [
    coreutils
    lsof
    dnsutils
    curl
    gzip # needed by logrotate scripts
    findutils
    rtorrent
  ];
  pyroPyEnv = pyrocore.passthru.pyEnv;

  setupLocalConfigFiles = ''
    fixFile() {
      local target=$1 from=$2
      if [[ ! -e $target ]] && [[ -L $target ]]; then
         rm -v -- "$target"
      elif [[ -e $target ]]; then
        if ${diffutils}/bin/diff -q "$target" "$from"; then
           return
        elif [[ ! -L $target ]]; then
          echo "warning: file $target differs from default $from" >&2
          return
        fi
        echo "Moving current file $target out of the way to update it." >&2
        mv -v "$target" "''${target}.bak"
      else
        mkdir -p "$(dirname -- "$target")"
      fi
      ln -vns "$(readlink -f "$from")" "$target"
    }

    ensurePyroConfigINI () {
      local conf=''${1:-$PYRO_CONFIG_DIR/config.ini} source=${pyroscopeConfig}
      fixFile "$conf" "$source"
    }

    ensureColorSchemes () {
      local target=''${1:-$PYRO_CONFIG_DIR/color-schemes}
      local -a sources=(${./color-schemes}/* ${pyrocore}/lib/pyroscope/color-schemes/*)
      for from in "''${sources[@]}"; do
        fixFile "$target/$(basename -- "$from")" "$from"
      done

      local colorsWant=${colorScheme} colorsCurrent colorsFile=$target/.current
      colorsCurrent=$(cat < "$colorsFile" 2>/dev/null || :)
      if [[ $colorsWant != "$colorsCurrent" && ! -L $colorsFile ]]; then
        echo "Setting the current colorscheme to $colorsWant" >&2
        echo "$colorsWant" > "$colorsFile" || :
      fi
    }

    ensurePyroConfigINI
    ensureColorSchemes
  '';

  startScript = writeShellApplication {
    name = "rtorrent-ps";
    text = ''
      export PATH=@out@/bin:$PATH
      export RT_HOME=''${RT_HOME-"${RT_HOME}"}
      export RT_SOCKET=''${RT_SOCKET-"${RT_SOCKET}"}
      export PYRO_CONFIG_DIR=''${PYRO_CONFIG_DIR-"${PYRO_CONFIG_DIR}"}
      ${lib.optionalString (!isNull RT_DOWNLOAD_PATH) ''export RT_DOWNLOAD_PATH=''${RT_DOWNLOAD_PATH:-"${RT_DOWNLOAD_PATH}"}''}
      mkdir -p "$PYRO_CONFIG_DIR"
      ${setupLocalConfigFiles}
      ${lib.fileContents ./start.sh}
    '';
    runtimeInputs = binPath;
    runtimeEnv = {
      RT_BIN = lib.getExe rtorrent;
      RT_INITRC = toString initRc;
    };
  };
in

stdenv.mkDerivation (fa: {
  pname = "rtorrent-ps";

  version = rtorrent.version + "+ps${version}";

  src = fetchFromGitHub {
    owner = "pyroscope";
    repo = "rtorrent-ps";
    inherit rev hash;
  };

  nativeBuildInputs = [
    lndir
    makeWrapper
    installShellFiles
    (pyroPyEnv.python.withPackages (ps: with ps; [ sphinx sphinx_rtd_theme ]))
  ];

  makeWrapperArgs = lib.concatStringsSep " " ([
    "--prefix PATH : ${lib.makeBinPath (["$out"] ++ binPath)}"
    "--run 'export RT_HOME=\${RT_HOME-\"${RT_HOME}\"}; export RT_SOCKET=\${RT_SOCKET-\"${RT_SOCKET}\"}; export PYRO_CONFIG_DIR=\${PYRO_CONFIG_DIR:-\"${PYRO_CONFIG_DIR}\"}'"
  ] ++ lib.optional (!isNull RT_DOWNLOAD_PATH) "--set-default RT_DOWNLOAD_PATH ${RT_DOWNLOAD_PATH}");

  postBuild = ''
    # Build documentation
    make -C docs html man
    # Create python-pyrocore: python interpreter with the appropriate packages available.
    # Also create wrappers for the pyrocore python scripts.
    makeWrapper ${pyroPyEnv.interpreter}      $out/bin/python-pyrocore ${fa.makeWrapperArgs}
    makeWrapper ${lib.getExe rtorrent-magnet} $out/bin/rtorrent-magnet ${fa.makeWrapperArgs}
    for exe in ${pyrocore}/bin/*; do
      baseName=$(basename "$exe")
      makeWrapper ${pyroPyEnv}/bin/"$baseName" $out/bin/"$baseName" ${fa.makeWrapperArgs}
    done
    install -m0755 ${lib.getExe startScript} $out/bin/${fa.pname}
    substituteInPlace $out/bin/${fa.pname} --replace-fail @out@ ${lib.placeholder "out"}
  '';

  postInstall = ''
    # man:rtorrent-ps(1)
    installManPage docs/build/man/rtorrent-ps.1
    # HTML docs
    mkdir -p $out/share/rtorrent-ps/
    cp -ar docs/build/html $out/share/rtorrent-ps/
    for dir in share lib/pyroscope; do
      mkdir -p $out/$dir
      for drv in ${rtorrent} ${pyroPyEnv}; do
        if [[ -e $drv/$dir ]]; then
          lndir $drv/$dir $out/$dir
        fi
      done
    done
  '';

  passthru = {
    inherit pyroPyEnv;
    inherit binPath;
    rtorrentPSVersion = version;
  };

  meta = { };
})
