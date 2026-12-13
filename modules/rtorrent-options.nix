#
# Common module of Nix options for rtrorrent configuration.
#
{ lib, config, pkgs, package, ... }:

let
  inherit (lib) types mkOption;

  # pyroscope config.ini
  configIniFormat = pkgs.formats.ini {
    listToValue = ls: lib.concatStringsSep "#\n    " ls;
  };

  pyroscopeDefaultConfig =
    let
      pyEnv = pkgs.python3.withPackages (ps: [ ps.ini2toml ps.tomlkit ps.configupdater ]);
      asTOML = pkgs.runCommand "pyroscope.toml"
        {
          nativeBuildInputs = [ pyEnv ];
        } "ini2toml ${./pyroscope.config.ini} > $out";
    in
    lib.importTOML asTOML;

  pyroscopeOptions = { config, ... }: {
    options = {
      settings = lib.mkOption {
        inherit (configIniFormat) type;
        default = { };
        description = ''
          Pyroscope settings. This is used to populate the `config.ini` that
          is pyroscope tools read.
        '';
      };

      "config.py" = lib.mkOption {
        type = types.path;
        default = package.pyroPyEnv + "/lib/pyroscope/config.py";
        description = ''
          Path to the pyroscope config.py to use. By default the default
          library location is used.
        '';
      };

      "config.ini" = lib.mkOption {
        type = types.package;
        description = ''
          The final pyroscope INI configuration file (derivation). This should
          be written to the appropriate location (so that pyroscope tools can
          find it).
        '';
      };
    };

    config = {
      settings = lib.mkMerge [
        # Default values set from the shipped template.
        (lib.mapAttrs (_: lib.mapAttrs (_: lib.mkDefault)) pyroscopeDefaultConfig)

        {
          # Point to the correct config.py
          GLOBAL.config_script = toString config."config.py";
        }
      ];

      "config.ini" = configIniFormat.generate "config.ini" config.settings;
    };
  };

  # Rate is always >= 0.
  # Either integer without unit or a string which is a number with the rate
  # suffix (K, M, G, T). A unitless rate is unually understood as kbit/s.
  rateType = types.either types.ints.positive (types.strMatching "[[:digit:]]+[KMGT]");

  # A size is similar to a rate in many ways, they use the same suffixes.
  sizeType = types.either types.ints.positive (types.strMatching "[[:digit:]]+[KMGT]");

  # Interval for "schedule" start and step times. Example values:
  # 4242 singular number (seconds), or 00:12:01:12, e.g.
  # formatted time [DD:]HH:MM[:SS].
  intervalType = types.oneOf [
    types.int
    (types.strMatching "[[:digit:]][[:digit:]](:[[:digit:]][[:digit:]]){1,3}")
  ];

  # A piece of rtorrent config code such that it can be supplied as a callback
  # to e.g. schedule, event handlers etc.
  #
  # TODO incomplete
  commandType = types.str;

  # For defining "method.insert =..."
  #
  #   method.insert = {name}, {type}[flags...], {text}
  #
  methodType = types.submodule (
    { name, ... }: {
      options = {
        name = mkOption {
          type = types.singleLineStr;
          default = name;
          description = ''
            The unique name of this method.
          '';
        };
        kind = mkOption {
          # multi rlookup
          type = types.enum [
            "multi"
            "simple"
            "value"
            "bool"
            "string"
            "list"
          ];
          default = "simple";
        };
        rlookup = mkOption {
          type = types.bool;
          default = false;
          description = "Only relevant for multi type";
        };
        private = mkOption {
          type = types.bool;
          default = false;
        };
        static = mkOption {
          type = types.bool;
          default = false;
        };
        const = mkOption {
          type = types.bool;
          default = false;
        };
        text = mkOption {
          type = types.nullOr commandType;
          description = "The command to run";
          default = null;
        };
      };

      config = { };
    }
  );

  # A scheduled action:
  #
  #   "schedule = {name}, {start}, {interval}, {text}"
  #
  scheduleType = types.submodule ({ name ? null, ... }: {
    options = {
      name = mkOption {
        type = types.singleLineStr;
        default = name;
        description = "The unique name of this schedule";
      };
      start = mkOption {
        type = intervalType;
        default = 0;
        description = "Start time";
      };
      interval = mkOption {
        type = intervalType;
        default = 0;
        description = "Run interval";
      };
      text = mkOption {
        type = commandType;
        description = "The action";
      };
    };
    config = { };
  }
  );

  # Watch directory specification
  #
  #  directory.watch.{type} = {path}, {expr}
  #
  watchDirectoryType = types.submodule ({ name, ... }: {
    options = {
      type = mkOption {
        type = types.enum [ "added" "ready" ];
      };
      path = mkOption {
        type = types.singleLineStr;
        default = name;
        description = "The path to watch";
      };
      expr = mkOption {
        type = commandType;
        description = "The action to perform on added file.";
      };
    };
    config = { };
  });

  simpleNestedSettingsType =
    with types;
    let
      base = inner: oneOf [ bool int str (lazyAttrsOf inner) ];
      nest = base nest;
    in
    lazyAttrsOf nest // { inherit (base raw) description; /* To avoid infinite recursion */ };

  setsPathOption =
    path:
    attrs@{ type, ... }:
    let
      setOptionType = types.submodule {
        options = lib.setAttrByPath path (lib.mkOption args);
      };
      args = {
        type = types.uniq (types.nullOr type);
        description = "Alternative path ${toString path}";
      }
      // lib.removeAttrs attrs [ "type" ];
    in
    mkOption (if path == [ ] then args else {
      type = with types; nullOr (coercedTo args.type (lib.setAttrByPath path) setOptionType);
      inherit (args) description;
    });

  fmtNestedSettings =
    cfgas:
    let
      go =
        path: as:
        let
          recurse = n: if (lib.tryEval as.${n}).success then go (path ++ [ n ]) as.${n} else [ ];
        in
        if lib.isAttrs as && !(as ? _leaf) then
          lib.concatMap recurse (lib.attrNames as)
        else
          lib.optional (as != null) {
            option = lib.concatStringsSep "." (path ++ lib.optionals (lib.isAttrs as) (as._key or [ ]));
            value = if lib.isAttrs as then as._value else as;
          };
    in
    lib.concatMapStringsSep "\n" ({ option ? "", value ? "" }: "${option} = ${fmtValue value}") (go [ ] cfgas);

  fmtValue =
    val:
    if lib.isBool val then if val then "yes" else "no"
    else if lib.isStringLike val || lib.isInt val || lib.isFloat val then toString val
    else builtins.throw "unhandled type: ${lib.typeOf val}";

  fmtMethodType =
    main: attrs:
    let f = x: lib.optional (attrs.${x} or false) x; in
    lib.concatStringsSep "|" ([ main ] ++ f "rlookup" ++ f "const" ++ f "static" ++ f "private");

  fmtMethod = x@{ name, kind, text ? null, ... }: ''
    method.insert = ${name}, ${fmtMethodType kind x}${lib.optionalString (text != null) ", ${text}"}
  '';

  fmtSchedule = { name, start, interval, text, }: ''
    schedule = ${name}, ${fmtValue start}, ${fmtValue interval}, ${text}
  '';

  fmtDirectoryWatch = { path, type, expr, }: ''
    branch = (os.path.exists,"${path}"), ((directory.watch.${type}, "${path}", ${expr}))
  '';

  slotsOption = as:
    setsPathOption [ "set" ] ({
      type = types.ints.positive;
      description = "Set the number of min/max slots";
    } // as);

  setValue = path: v: {
    _key = path;
    _leaf = true;
    _value = v;
  };
in
{
  freeformType = simpleNestedSettingsType;

  options = {
    network = {
      listen.port = lib.mkOption {
        type = types.raw; # XXX
        apply =
          as:
          if as.range or null != null then
            setValue [ "range" "set" ] as.range
          else if as.random or null != null then
            setValue [ "random" "set" ] as.random
          else if as.set or null != null then
            setValue [ "set" ] as.set
          else
            setValue [ "set" ] as;
        description = ''
          Network listening port. Many possible values:

            (1) Set exactly port:
                network.listen.port.set = <PORT>

            (2) Specify a range to pick the port from:
                network.listen.port.range.set = <RANGE>

            (3) Tell rTorrent to assign a random port:
                network.listen.port.random.set = <BOOL>
        '';
      };

      send_buffer.size = setsPathOption [ "set" ] {
        type = sizeType;
        description = ''
          Too low value for send buffer size may cause lower
          throughput on higher latency connections.
        '';
      };

      receive_buffer.size = setsPathOption [ "set" ] {
        type = sizeType;
        description = ''
          Too low value for receive buffer size can cause lower
          throughput on higher latency connections.
        '';
      };

      prefer.ipv6 = setsPathOption [ "set" ] {
        type = types.bool;
        description = ''
          Prefer IPv6 connections.
        '';
      };

      max_open_sockets = setsPathOption [ "set" ] {
        type = types.int;
      };

      http.dns_cache_timeout = setsPathOption [ "set" ] {
        type = types.int;
      };
    };

    ratio = {
      #enable =
      #ratio.min = setsPathOption ["set"] { type = types.int; };
      #ratio.max = setsPathOption ["set"] { type = types.int; };
    };

    throttle = {
      global_up = setsPathOption [ "max_rate" "set_kb" ] {
        type = rateType;
        description = ''
          Set the global upload rate (throttle).

          throttle.FOO.BAR.set = INT
          throttle.FOO.BAR.set_kb = STR
        '';
      };
      global_down = setsPathOption [ "max_rate" "set_kb" ] {
        type = rateType;
        description = ''
          Set the global download rate (throttle).

          throttle.FOO.BAR.set = INT
          throttle.FOO.BAR.set_kb = STR
        '';
      };

      max_downloads.global = slotsOption {
        description = ''
          Maximum number of global simultaneous downloads.
        '';
      };

      max_uploads.global = slotsOption {
        description = ''
          Maximum number of global simultaneous uploads.
        '';
      };

      max_downloads.set = setsPathOption [ ] {
        type = types.ints.positive;
        description = ''
          Maximum number of simultaneous downloads per torrent.
        '';
      };

      max_uploads.set = setsPathOption [ ] {
        type = types.ints.positive;
        description = ''
          Maximum number of simultaneous uploads per torrent.
        '';
      };
      max_peers.seed = slotsOption {
        description = ''
          Maximum number of peers to connect to per torrent while
          seeding.
        '';
      };
      max_peers.normal = slotsOption {
        description = ''
          Maximum number of peers to connect to per torrent while
          downloading.
        '';
      };
      min_peers.seed = slotsOption {
        description = ''
          Minimum number of peers to connect to per torrent while
          seeding.

          Note: the min peers values are responsible for asking more
          peers during an announce request.
        '';
      };
      min_peers.normal = slotsOption {
        description = ''
          Minimum number of peers to connect to per torrent while
          downloading.

          Note: the min peers values are responsible for asking more
          peers during an announce request.
        '';
      };
      min_downloads = slotsOption { };
      min_uploads = slotsOption { };
    };

    trackers = {
      numwant = setsPathOption [ "set" ] {
        type = types.ints.positive;
      };
    };

    system = {
      file.allocate = setsPathOption [ "set" ] {
        type = types.bool;
      };
      umask = setsPathOption [ "set" ] {
        type = types.str;
      };
      sockets.files.min_alloc = setsPathOption [ "set" ] {
        type = types.ints.positive;
      };
    };

    keys.layout = setsPathOption [ "set" ] {
      type = types.enum [ "qwerty" "azerty" "qwertz" "dvorak" ];
      description = ''
        Set keymap according to a layout. Available options: qwerty|azerty|qwertz|dvorak
      '';
    };

    protocol.pex = setsPathOption [ "set" ] {
      type = types.bool;
    };

    protocol.encryption = setsPathOption [ "set" ] {
      # "handshake_require stream_prefer" ];
      type =
        let base = [ "deny" "allow" "prefer" "require" ]; in
        types.enum (base ++ lib.map (x: "handshake_${x.handshake},stream_${x.stream}") (lib.cartesianProduct { handshake = base; stream = base; }));
    };

    pieces = {
      memory.max = setsPathOption [ "set" ] {
        type = sizeType;
        description = ''
          Limits the amount of memory address space used to mapping file chunks.-

          You may want to increase this for performance gain when there
          is a lot of chunks.

          Default is 1 GB.
        '';
      };
      preload = {
        type = setsPathOption [ "set" ] {
          type = types.enum [ 0 1 2 ];
          description = ''
            0 = off

            1 = Madvise

            2 = Direct paging: shuold only be used when madvise is not
              available...

            pieces.preload.min_size.set = 262144
            pieces.preload.min_rate.set = 5120
          '';
        };
        min_rate = setsPathOption [ "set" ] { type = rateType; };
        min_size = setsPathOption [ "set" ] { type = sizeType; };
      };
    };

    trackerAliases = mkOption {
      type = types.lazyAttrsOf types.str;
      default = { };
      description = ''
        Tracker aliases. Value is alias for the key.
      '';
    };

    pyro.categories = mkOption {
      type = types.lazyAttrsOf types.raw;
      default = { };
      description = ''
        Categories, often decided by which tracker a torrent came from. The empty
        string category is for uncategorized items.
      '';
    };

    dhtBootstrapNodes = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = ''
        List of dht nodes to bootstrap with.
      '';
    };

    directoryWatches = mkOption {
      type = types.lazyAttrsOf watchDirectoryType;
      default = { };
      description = ''
        Directory watches to create.
      '';
    };

    methods = mkOption {
      type = types.lazyAttrsOf methodType;
      default = { };
      description = ''
        Custom methods to define.
      '';
    };

    schedules = mkOption {
      type = types.lazyAttrsOf scheduleType;
      default = { };
      description = ''
        Scheduled actions to define.
      '';
    };

    extraConfig = mkOption {
      type = types.lines;
      default = "";
      description = ''
        Additional configuration file content. Appended to the generated
        rtorrent.rc
      '';
    };

    generatedConfig = mkOption {
      type = types.lines;
      default = "";
      internal = true;
      description = "The generated rtorrent.rc contents.";
    };

    pyroscope = mkOption {
      type = types.submodule pyroscopeOptions;
      default = { };
      description = ''
        Pyroscope settings.
      '';
    };
  };

  config = {
    #network.listen.port = lib.mkDefault { range = "61000-62000"; };
    network.http.dns_cache_timeout = lib.mkDefault 25;
    network.prefer.ipv6.set = lib.mkDefault true;

    protocol.pex = lib.mkDefault true;

    system = {
      file.allocate = lib.mkDefault true;
      files = {
        advise_random.set = lib.mkDefault true;
        advise_random.hashing.set = lib.mkDefault true;
        session.fdatasync.set = lib.mkDefault true;
      };
      umask = lib.mkDefault "0027";
    };

    trackers.numwant = lib.mkDefault 80;

    throttle = {
      min_peers.normal = lib.mkDefault 20;
      max_peers.normal = lib.mkDefault 60;
      min_peers.seed = lib.mkDefault 30;
      max_peers.seed = lib.mkDefault 80;
      max_uploads.set = lib.mkDefault 100;
      max_uploads.global = lib.mkDefault 250;
      max_downloads.set = lib.mkDefault 50;
      max_downloads.global = lib.mkDefault 250;
    };

    keys.layout = lib.mkDefault "dvorak";

    ui.input.history.size.set = lib.mkDefault 2000;
    ui.focus.page_size.set = lib.mkDefault 0;
    #ui.keymap.style.set  = "vi";

    methods = { };

    schedules = {
      "local_address.ipv4" = {
        interval = 300;
        text = "((myip.update.ipv4, ((myip.opendns.ipv4))))";
      };
      "local_address.ipv6" = {
        interval = 300;
        text = "((myip.update.ipv6, ((myip.opendns.ipv6))))";
      };
    };

    pyro.categories."" = { };

    trackerAliases = {
      "nyaa.tracker.wf" = "Nyaa";
      "tleechreload.org" = "TorrentLeech";
      "torrentleech.org" = "TorrentLeech";
      "bt.t-ru.org" = "RuTracker";
      "bt2.t-ru.org" = "RuTracker";
      "bt3.t-ru.org" = "RuTracker";
      "bt4.t-ru.org" = "RuTracker";
    };

    directoryWatches = {
      "~/Downloads" = {
        type = "added";
        expr = "load.start_verbose.if_exists";
      };
    };

    generatedConfig = ''
      ### Settings ###
      ${fmtNestedSettings (lib.removeAttrs config [
        "_module"
        "generatedConfig"
        "pyro"
        "methods"
        "schedules"
        "directoryWatches"
        "trackerAliases"
        "extraConfig"
        "dhtBootstrapNodes"
        "pyroscope"
      ])}

      ### Categories ###
      ${lib.concatMapAttrsStringSep "\n" (k: _: "pyro.category.add = \"${k}\"") config.pyro.categories}

      ### Tracker aliases ###
      ${lib.concatMapAttrsStringSep "\n" (
        k: v: "trackers.alias.set_key = \"${k}\", \"${v}\""
      ) config.trackerAliases}

      ### DHT Nodes ###
      ${lib.concatMapStringsSep "\n" (
        addr: ''schedule = "dht_node:${addr}", 5, 0, ((dht.add_node, "${addr}"))''
      ) config.dhtBootstrapNodes}

      ### Methods ###
      ${lib.concatMapAttrsStringSep "\n" (_: fmtMethod) config.methods}

      ### Schedules ###
      ${lib.concatMapAttrsStringSep "\n" (_: fmtSchedule) config.schedules}

      ### Watch directories
      ${lib.concatMapAttrsStringSep "\n" (_: fmtDirectoryWatch) config.directoryWatches}

      ### Additional settings
      ${config.extraConfig}
    '';
  };
}
