{
  config,
  lib,
  pkgs,
  ...
}:
let
  configDir = "~/repos/nixos-configs";
in
{
  imports = [
    ./theme.nix
    ./nvim
    ./git.nix
    ./gh.nix
    ./tmux.nix
    ./ghostty.nix
    ./claude-code.nix
    ./process-compose.nix
  ];

  home.shellAliases = rec {
    nrs = "sudo nixos-rebuild switch --flake ${configDir} --log-format internal-json |& nom --json && exec zsh";
    nrt = "sudo nixos-rebuild test --flake ${configDir} --log-format internal-json |& nom --json && exec zsh";
    nru = "nix flake update --flake ${configDir} && ${nrs}";
    gacp = "gaa && gcn! && gpf";
    cat = "bat --paging=never --style=header,grid,header-filesize,header";
    ndr = "nix-direnv-reload";
    nix-build = "nom-build";
    nix-shell = "nom-shell --run zsh";
    fb = "feedback -- ";
    gpb = "git fetch -p && for branch in $(git for-each-ref --format '%(refname) %(upstream:track)' refs/heads | awk '$2 == \"[gone]\" {sub(\"refs/heads/\", \"\", $1); print $1}'); do git branch -D $branch; done";
    wss = "watson start supercede";
    ws = "watson stop";
  };

  programs = {
    home-manager.enable = true;
    autojump.enable = true;
    lazygit = {
      enable = true;
      settings = {
        gui = {
          skipDiscardChangeWarning = true;
          theme =
            let
              # default blue selection bg is too bright against the white fg,
              # esp. in merge conflict hunks
              selectionBg = if config.theme.dark then "#2f3547" else "#dfe3ea";
            in
            {
              selectedLineBgColor = [ selectionBg ];
              selectedRangeBgColor = [ selectionBg ];
            };
        };
        refresher.refreshInterval = 60;
        # delta picks both its diff backgrounds and its syntax theme from this
        git.pagers = [
          { pager = "delta ${if config.theme.dark then "--dark" else "--light"} --paging=never"; }
        ];
      };
    };

    zsh = {
      enable = true;
      autosuggestion = {
        enable = true;
        # the default fg=8 resolves to the sweet theme's bright black #282c34,
        # which is nearly the background #161925 and unreadable
        highlight = "fg=#7a8194";
      };
      enableCompletion = true;
      syntaxHighlighting.enable = true;
      initContent = pkgs.lib.mkOrder 550 ''
        fpath+="/etc/profiles/per-user/maksim/share/zsh/site-functions"
        gbdr(){ git branch -D $1; git push -d origin $1 }
        nix(){ if [[ -t 1 && ( $1 == build || $1 == shell || $1 == develop ) ]]; then nom "$@"; else command nix "$@"; fi }
      '';
      oh-my-zsh = {
        enable = true;
        plugins = [
          "copybuffer"
          "copyfile"
          "dirhistory"
          "git"
          "history"
          "web-search"
        ];
        theme = "agnoster";
        # agnoster paints its segments in the terminal's *default* foreground,
        # which on a light palette is dark text on its dark context segment.
        # SOLARIZED_THEME=light is agnoster's own switch to white segment text.
        extraConfig =
          "DISABLE_MAGIC_FUNCTIONS=true;" + lib.optionalString (!config.theme.dark) " SOLARIZED_THEME=light;";
      };
    };

    direnv = {
      enable = true;
      enableZshIntegration = true;
      nix-direnv.enable = true;
    };

    ssh = {
      enable = true;
      enableDefaultConfig = false;
      settings = {
        "*" = {
          ForwardAgent = false;
          AddKeysToAgent = "yes";
          Compression = false;
          ServerAliveInterval = 30;
          ServerAliveCountMax = 3;
          HashKnownHosts = false;
          UserKnownHostsFile = "~/.ssh/known_hosts";
          ControlMaster = "no";
          ControlPath = "~/.ssh/master-%r@%n:%p";
          ControlPersist = "no";
          IdentityFile = "~/.ssh/id_ed25519";
        };

        miniature-train = {
          HostName = "192.168.178.107";
          User = "m1-s";
        };
      };
    };
  };

  # Persistent user ssh-agent with a fixed socket (replaces the per-session
  # NixOS programs.ssh.startAgent), so we can reliably seed it on login.
  services.ssh-agent.enable = true;

  # The key is passphraseless, so load it into the agent on every login.
  # Without this the agent starts empty after each reboot and ForwardAgent
  # has nothing to forward until a manual `ssh-add`.
  systemd.user.services.ssh-add-key = {
    Unit = {
      Description = "Add ssh key to the agent";
      Requires = [ "ssh-agent.service" ];
      After = [ "ssh-agent.service" ];
      ConditionPathExists = "%h/.ssh/id_ed25519";
    };
    Service = {
      Type = "oneshot";
      Environment = "SSH_AUTH_SOCK=%t/ssh-agent";
      ExecStart = "${pkgs.openssh}/bin/ssh-add %h/.ssh/id_ed25519";
    };
    Install.WantedBy = [ "default.target" ];
  };

  home.packages = [
    (pkgs.writeShellScriptBin "nbr" ''
      machine="$1"; shift
      exec nom build --max-jobs 0 --builders-use-substitutes --builders "ssh-ng://$machine x86_64-linux - 64 1 nixos-test,kvm" "$@"
    '')
  ]
  ++ (with pkgs; [
    bat
    cachix
    delta
    cntr
    curl
    discord
    duf
    feedback
    firefox
    git-crypt
    hollywood
    htop
    httpie
    jo
    jq
    libreoffice
    magic-wormhole
    mtr
    fastfetch
    niv
    nix-diff
    nix-output-monitor
    nix-tree
    nixfmt
    nixos-anywhere
    scanmem
    shfmt
    signal-desktop
    sl
    slack
    spotify
    thunderbird
    tig
    tree
    unrar
    vimgolf
    vimv
    vlc
    vscodium
    watson
    websocat
    wget
    wgnord
  ]);
}
