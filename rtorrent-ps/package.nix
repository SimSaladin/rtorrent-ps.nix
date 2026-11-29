{ lib
, fetchFromGitHub
, stdenv
, installShellFiles
, writeShellApplication
, makeWrapper

, rev
, hash

, lndir
, coreutils
, dnsutils
, curl
, lsof
, gzip
, findutils
, diffutils
, pyrocore
, rtorrentPSVersion
, rtorrent
, rtorrent-magnet
, rtorrent-config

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
  pyroPyEnv = pyrocore.passthru.pyEnv;

  rtorrentConfigString = ''
    # Load pyrocore settings
    ${pyrocore.passthru.rtorrentConfigString}
  '';

  binPath = [
    coreutils
    lsof
    dnsutils
    curl
    gzip # needed by logrotate scripts
    findutils
    rtorrent
  ];

  ensurePyroConfigINI = ''
    ensurePyroConfigINI () {

      local conf=$PYRO_CONFIG_DIR/config.ini
      local source=${pyroscopeConfig}

      if [[ ! -e $conf ]]; then
        echo "Writing default pyroscope config.ini to $conf" >&2
        if [[ -L $conf ]]; then
          rm -v -- "$conf"
        fi
        ln -ns "$source" "$conf"
      elif ${diffutils}/bin/diff -q "$conf" "$source"; then
        :
      elif [[ -L $conf ]]; then
        echo "Replacing old pyroscope config.ini with new" >&2
        mv "$conf" "''${conf}.bak"
        ln -ns "$source" "$conf"
      else
        echo "warning: pyroscope config at $conf does not match expected $source" >&2
      fi
    }

    ensurePyroConfigINI
  '';

  ensureColorSchemes = ''
    ensureColorSchemes () {

      local dir=$PYRO_CONFIG_DIR/color-schemes
      local -a srcs=(
        ${./color-schemes}/*
        ${pyrocore}/lib/pyroscope/color-schemes/*
      )

      if [[ ! -e $dir ]]; then
        mkdir -p "$dir"
      fi

      local path fname
      for path in "''${srcs[@]}"; do
        fname=$(basename -- "$path")
        if ! [[ -e $dir/$fname ]]; then
          if [[ -L $dir/$fname ]]; then
            rm -v -- "$dir/$fname"
          fi
          ln -ns "$(readlink -f "$path")" "$dir/$fname"
        fi
      done

      echo ${colorScheme} > "$dir/.current" || :
    }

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
      ${ensurePyroConfigINI}
      ${ensureColorSchemes}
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
  inherit (rtorrent) version;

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
    inherit rtorrentPSVersion rtorrentConfigString pyroPyEnv binPath;
  };
})
