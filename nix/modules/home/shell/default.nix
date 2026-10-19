{
  pkgs,
  lib,
  config,
  inputs,
  ...
}:
let
  wezterm_shell_integration = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/wezterm/wezterm/refs/heads/main/assets/shell-integration/wezterm.sh";
    hash = "sha256-GQGDcxMHv04TEaFguHXi0dOoOX5VUR2He4XjTxPuuaw=";
  };

  # Fix pre-commit hooks breaking after nix-collect-garbage
  # Nixpkgs patches the hook template to use hardcoded /nix/store paths,
  # which breaks when packages are updated and old paths are garbage collected.
  # This removes that patch to restore upstream behavior (PATH-based resolution).
  # See: https://github.com/pre-commit/pre-commit/issues/2497
  # Override hunk to 0.19.0 (nixpkgs unstable has 0.18.0)
  hunk =
    let
      version = "0.19.0";
      src = pkgs.fetchFromGitHub {
        owner = "modem-dev";
        repo = "hunk";
        tag = "v${version}";
        hash = "sha256-PWblqDS86PaSl5ToFawCNGTxmrWcmoBAfq8R5lMDbyk=";
      };
      node_modules = pkgs.unstable.hunk.node_modules.overrideAttrs {
        inherit version src;
        outputHash = "sha256-Ixsv2wXb39kSRck9ZbjJjRlzn4KS2fkfl3v4MEeD7cE=";
      };
    in
    pkgs.unstable.hunk.overrideAttrs (oldAttrs: {
      inherit version src;
      patches = [ ./apex-extensions.patch ];
      # The postPatch from nixpkgs is for 0.18.0 and doesn't apply to 0.19.0
      postPatch = "";
      # Use our updated node_modules
      configurePhase = ''
        runHook preConfigure
        cp -R ${node_modules}/. .
        chmod -R u+w node_modules
        find packages -type d -name node_modules -exec chmod -R u+w {} \;
        runHook postConfigure
      '';
      # Skip the skill path test since we removed the postPatch
      installCheckPhase = ''
        runHook preInstallCheck
        $out/bin/hunk --version | grep -F ${version}
        runHook postInstallCheck
      '';
    });

  pre-commit-fixed = pkgs.unstable.pre-commit.overrideAttrs (oldAttrs: {
    patches = builtins.filter (p: baseNameOf (toString p) != "hook-tmpl.patch") (
      oldAttrs.patches or [ ]
    );

    postPatch = ''
      substituteInPlace pre_commit/languages/python.py \
        --subst-var-by virtualenv ${pkgs.unstable.python3Packages.virtualenv}
      substituteInPlace pre_commit/languages/node.py \
        --subst-var-by nodeenv ${pkgs.unstable.python3Packages.nodeenv}

      # Don't write hardcoded Python path into generated hooks, so they
      # always fall through to the PATH-based "command -v pre-commit" lookup.
      substituteInPlace pre_commit/commands/install_uninstall.py \
        --replace-fail \
          "hook_file.write(f'INSTALL_PYTHON={shlex.quote(sys.executable)}\n')" \
          "hook_file.write('INSTALL_PYTHON=\n')"
    '';

    doCheck = false;
    pytestCheckPhase = "true";
  });
in
{
  # ************************************************************************************************
  # SHELLS
  programs.bash = {
    enable = true;
    initExtra =
      # bash
      ''
        # home-manager home.sessionPath always appends vars, but we need prepending
        export PATH=$HOME/.local/bin:$PATH

        # auto start xonsh after sourcing all the relevant home-manager things
        # if [[ $(${pkgs.procps}/bin/ps -p $PPID -o "ucomm=") != "xonsh" && -z ''${BASH_EXECUTION_STRING} && ''${SHLVL} == 1 ]]
        # then
        #   shopt -q login_shell && LOGIN_OPTION='--login' || LOGIN_OPTION='''
        #   exec xonsh $LOGIN_OPTION
        # fi
      '';
  };

  programs.fish = {
    enable = true;
    package = pkgs.unstable.fish;
    # Disabled until home-manager backports the fix for Fish 4.8.0 removing
    # share/fish/tools/create_manpage_completions.py (see home-manager#9555)
    generateCompletions = false;
  };

  programs.zsh = {
    enable = true;
    package = pkgs.unstable.zsh;
    dotDir = "${config.xdg.configHome}/zsh";
    defaultKeymap = "viins";
    enableCompletion = true;
    history = {
      append = true;
      expireDuplicatesFirst = true;
    };
    autocd = true;
    shellAliases = {
      # cd-ing shortcuts.
      "-" = "cd -";
      ".." = "cd ..";
      "," = "cd ..";
      ",," = "cd ../..";
      ",,," = "cd ../../..";
      ",,,," = "cd ../../../..";
      # eza instead of ls
      ls = "eza";
      la = "eza -a";
      ll = "eza -lg";
      lla = "eza -lga";
      lt = "eza -lT";
      lta = "eza -alT";
      # safe remove
      rm = "rm -i";
    };
    # plugins
    syntaxHighlighting.enable = true;
    autosuggestion.enable = true;
    historySubstringSearch.enable = true;
    zsh-abbr = {
      enable = true;
      abbreviations = {
        gco = "git checkout";
        gfo = "git fetch origin";
        gpu = "git pull";
        l = "less";
        grep = "grep --color";
        oc = "opencode";
        occ = "opencode --continue";

        "sfr" = "sf project retrieve start";
        "sfd" = "sf project deploy start";
      };
    };
    plugins = [
      {
        name = "vi-mode";
        src = pkgs.unstable.zsh-vi-mode;
        file = "share/zsh-vi-mode/zsh-vi-mode.plugin.zsh";
      }
      {
        name = "fzf-tab";
        src = pkgs.sebe.zsh-fzf-tab-patched;
        file = "share/fzf-tab/fzf-tab.plugin.zsh";
      }
      {
        name = "you-should-use";
        src = pkgs.unstable.zsh-you-should-use;
        file = "share/zsh/plugins/you-should-use/you-should-use.plugin.zsh";
      }
      # {
      #   name = "forge";
      #   src = pkgs.sebe.forge-zsh-plugin;
      #   file = "share/forge-zsh-plugin/forge.plugin.zsh";
      # }
    ];
    sessionVariables = {
      CARAPACE_BRIDGES = "zsh,fish,bash,inshellisense";
      ZVM_SYSTEM_CLIPBOARD_ENABLED = true;
      ZVM_INIT_MODE = "sourcing";
      ZVM_TERM = "xterm-256color";
      ZVM_VI_HIGHLIGHT_BACKGROUND = "#524f67";
      KEYTIMEOUT = 1;
    };
    initContent =
      # bash
      ''
        # Source ~/.env if it exists
        [[ -f ~/.env ]] && source ~/.env

        # home-manager home.sessionPath always appends vars, but we need prepending
        export PATH=$HOME/.local/bin:$PATH:/usr/local/bin

        # Turn off all beeps
        # unsetopt BEEP
        # Turn off autocomplete beeps
        unsetopt LIST_BEEP

        zvm_config() {
          ZVM_LINE_INIT_MODE=$ZVM_MODE_INSERT
        }
        zvm_config;

        zstyle ':completion:*' format $'Completing %d'
        zstyle ':fzf-tab:complete:cd:*' fzf-preview 'eza -1 --color=always $realpath'
        zstyle ':completion:*' menu no
        zstyle ':completion:*:descriptions' format '[%d]'
        # zstyle ':completion:*' list-colors $${(s.:.)LS_COLORS}

        happ() {
          heroku auth:whoami &> /dev/null
          if [[ $? -ne 0 ]] then
            echo "Not logged in to Heroku. Please run 'heroku auth:login' first."
            return 1;
          fi
          local choice=$(bkt --ttl=1week --stale=2m -- heroku apps:list --all --json | jq -r '.[] | .name' | fzf --layout reverse --height=40% --border)
          if [[ -z "$choice" ]]; then
            echo "No app selected."
            return 1
          fi
          export HEROKU_APP=$choice
        }

        source "${wezterm_shell_integration}"
      '';
  };

  # ************************************************************************************************
  # PROMPTS

  # programs.oh-my-posh = {
  #   enable = true;
  #   package = pkgs.unstable.oh-my-posh;
  #   settings = builtins.fromJSON (builtins.unsafeDiscardStringContext (builtins.readFile ./rosepine.omp.json));
  #   enableFishIntegration = true;
  #   enableZshIntegration = true;
  #   enableBashIntegration = true;
  # };

  programs.starship = {
    enable = true;
    package = pkgs.unstable.starship;
    enableZshIntegration = true;
  };

  # ************************************************************************************************
  # TOOLS

  programs.bat = {
    enable = true;
    package = pkgs.unstable.bat;
    extraPackages = with pkgs.unstable.bat-extras; [
      batdiff
      # batgrep
      batman
    ];
  };

  programs.broot.enable = true;

  programs.carapace = {
    enable = true;
    package = pkgs.unstable.carapace;
    enableFishIntegration = true;
    enableZshIntegration = true;
  };

  programs.delta = {
    enable = true;
    package = pkgs.unstable.delta;
    enableGitIntegration = true;
    options = {
      line-numbers = true;
      navigate = true;
      dark = true;
      tabs = 4;
      syntax-theme = "rose-pine";
    };
  };

  programs.direnv = {
    enable = true;
    package = pkgs.unstable.direnv;
    enableZshIntegration = true;
  };

  programs.ondir = {
    enable = true;
    package = pkgs.unstable.ondir;
    enableZshIntegration = true;
    config =
      #bash
      ''
        enter ~/workspace/([^/]+)
          # Check if this is a git repo with pre-commit config but no hooks installed
          if [ -d .git ] && [ -f .pre-commit-config.yaml ] && [ ! -f .git/hooks/pre-commit ]; then
            echo "📦 Installing pre-commit hooks..."
            pre-commit install
            # Future: Uncomment to install other hook types
            # pre-commit install --hook-type pre-push
            # pre-commit install --hook-type commit-msg
          fi
      '';
  };

  programs.eza = {
    enable = true;
    package = pkgs.unstable.eza;
    enableFishIntegration = true;
    enableZshIntegration = true;
  };

  programs.fd = {
    enable = true;
    package = pkgs.unstable.fd;
  };

  programs.fzf = {
    enable = true;
    package = pkgs.unstable.fzf;
    enableFishIntegration = true;
    enableZshIntegration = true;
    tmux.enableShellIntegration = true;
  };

  programs.git = {
    enable = true;
    settings = {
      user = {
        # signingkey = "B24A1D10508180D8";
        email = "sebastian.bresin@gmail.com";
        name = "Sebastian Bresin";
      };
      init.defaultBranch = "main";
      # commit.gpgsign = true;
      pull.rebase = false;
      # rebase.autosquash = true;
      dir.workspace = "$HOME/workspace";
    };
  };

  programs.gh = {
    enable = true;
    package = pkgs.unstable.gh;
    gitCredentialHelper.enable = true;
    extensions = [ ]; # not setting it to allow local installation of extensions
    settings = {
      # git_protocol = "ssh";
      prompt = "enabled";
    };
  };

  programs.gpg = {
    enable = true;
    package = pkgs.unstable.gnupg;
  };

  services.gpg-agent = {
    enable = true;
    pinentry.package = pkgs.unstable.pinentry-curses;
    enableBashIntegration = true;
    enableZshIntegration = true;
  };

  programs.lazygit = {
    enable = true;
    package = pkgs.unstable.lazygit;
  };

  programs.mise = {
    enable = true;
    package = pkgs.unstable.mise;
    enableFishIntegration = true;
    enableZshIntegration = true;
  };

  programs.nix-your-shell = {
    enable = true;
    package = pkgs.unstable.nix-your-shell;
    enableFishIntegration = true;
    enableZshIntegration = true;
  };

  programs.ripgrep = {
    enable = true;
    package = pkgs.unstable.ripgrep;
  };

  programs.zoxide = {
    enable = true;
    package = pkgs.unstable.zoxide;
    enableFishIntegration = true;
    enableZshIntegration = true;
  };

  programs.tmux = {
    enable = true;
    package = pkgs.unstable.tmux;
    sensibleOnTop = true;
    terminal = "tmux-256color";
    extraConfig = lib.mkOrder 2000 ''
      source-file ~/.config/tmux/tmux.local.conf
    '';
  };

  programs.sesh = {
    enable = true;
    package = pkgs.unstable.sesh;
    fzfPackage = pkgs.unstable.fzf;
    zoxidePackage = pkgs.unstable.zoxide;
    enableAlias = true;
    enableTmuxIntegration = true;
    tmuxKey = "s";
    icons = true;
    settings = { };
  };

  # Prevent home-manager from managing sesh.toml (we stow it instead)
  home.file.".config/sesh/sesh.toml".enable = false;

  # ************************************************************************************************
  # STACKS
  programs.poetry = {
    enable = true;
    package = pkgs.poetry;
  };

  # ************************************************************************************************
  # VARS & PACKAGES

  home.sessionVariables = {
    EDITOR = "nvim";
    # persist bkt cache across reboots (default /tmp is wiped by tmpfs root)
    BKT_CACHE_DIR = "$HOME/.cache/bkt";
    # disable heroku cli telemetry
    DISABLE_TELEMETRY = "true";
    HEROKU_DISABLE_TELEMETRY = "true";
    # disable salesforce cli telemetry, faster rest deploys, better coverage calculation
    SF_DISABLE_TELEMETRY = "true";
    SF_ORG_METADATA_REST_DEPLOY = "true";
    SF_IMPROVED_CODE_COVERAGE = "true";
    SF_CARAPACE_SPEC_MACROS_FILE = "$HOME/.config/carapace/sf-macros.yaml";
    # fzf with rose-pine colors
    FZF_DEFAULT_OPTS = ''
      --color=bg+:#1f1d2e,spinner:#9ccfd8,hl:#c4a7e7
      --color=fg:#908caa,header:#c4a7e7,info:#ebbcba,pointer:#9ccfd8
      --color=marker:#9ccfd8,fg+:#e0def4,prompt:#ebbcba,hl+:#c4a7e7
    '';
    # use same poetry config on macOS & Linux
    POETRY_CONFIG_DIR = "$HOME/.config/pypoetry";
    VIRTUALENV_HOME = "$HOME/.virtualenvs";
  };

  home.packages =
    with pkgs.unstable;
    [
      # use rust coreutils over gnu, only at user level for now
      (lib.hiPrio pkgs.unstable.uutils-coreutils-noprefix)
      # (lib.hiPrio pkgs.unstable.uutils-findutils)
      git-crypt
      dig
      # nix tools
      alejandra
      nh
      nurl
      nix-update
      devbox
      statix
      # languageservers
      nil
      lua-language-server
      luaformatter
      efm-langserver
      marksman
      typescript-go
      # stacks
      gcc
      gnumake
      nodejs
      pnpm
      temurin-bin
      go
      rustup
      (pkgs.writeShellScriptBin "python" ''
        export LD_LIBRARY_PATH="$NIX_LD_LIBRARY_PATH:$LD_LIBRARY_PATH"
        exec ${pkgs.unstable.python3}/bin/python "$@"
      '')
      (pkgs.writeShellScriptBin "python3" ''
        export LD_LIBRARY_PATH="$NIX_LD_LIBRARY_PATH:$LD_LIBRARY_PATH"
        exec ${pkgs.unstable.python3}/bin/python "$@"
      '')
      uv
      ruff
      sqruff
      buf
      protobuf
      actionlint
      # wasm
      # TODO: create a devshell with these
      # binaryen
      # wasm-bindgen-cli
      # wasm-tools
      # wasm-pack
      # twiggy
      # CLI tools
      android-tools
      bkt
      bitwarden-cli
      file
      btop
      chafa
      copier
      fx
      gh-dash
      jira-cli-go
      glow
      go-grip
      httpie
      hunk
      jq
      openssl
      xxd
      just
      jwt-cli
      lsof
      miller
      ngrok
      pinact
      pre-commit-fixed
      sad
      stow
      tabiew
      unar
      unzip
      zip
      wget
      yq
      # pkgs.sebe.git-amnesia
      # LLM stuff
      pkgs.sebe.opencode2
      codex
      # claude-code
      # inputs.forgecode.packages.${pkgs.system}.forge
      rtk
      github-mcp-server
      terraform-mcp-server
      mermaid-cli

      # pkgs.sebe.docs-mcp-server
      pkgs.sebe.chrome-devtools-mcp
      pkgs.unstable.playwright-mcp
      # pkgs.sebe.workspace-mcp
      # platform tools
      act
      caddy
      fastly
      awscli2
      google-cloud-sdk
      heroku
      terraform
      tflint
      xcaddy
      # sfdc development
      pkgs.sebe.sf-cli
      pkgs.sebe.oclif
      # xonsh with xontribs
      pkgs.sebe.xonsh
    ]
    ++
      # terminal clipboard
      lib.optionals pkgs.stdenv.hostPlatform.isLinux [
        wl-clipboard
        xclip
        xsel
      ];
}
