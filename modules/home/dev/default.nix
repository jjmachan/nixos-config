# The terminal dev setup shared by every machine: shell, editor, git, herdr,
# CLI tools. Importing this module turns it on; hosts only set dev.* options.
{pkgs, lib, config, inputs, ...}: let
  cfg = config.dev;
  herdr = inputs.herdr.packages.${pkgs.stdenv.hostPlatform.system}.default;
in {
  options.dev.repoPath = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    example = "/home/jjmachan/.config/nixos";
    description = ''
      Checkout of this repo on the machine, if any. Steps that need live repo
      files (not store copies), such as linking herdr plugins, skip when null.
    '';
  };

  options.dev.homeRepoPath = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    example = "/Users/jjmachan/workspace/personal";
    description = ''
      Checkout of the personal Home Repo on the machine, if any. Its skills/
      folders are linked live into ~/.claude/skills; skipped when null.
    '';
  };

  config = {
    home.packages = import ./packages.nix pkgs herdr;

    # Neovim — LazyVim manages its own plugins
    programs.neovim = {
      enable = true;
      defaultEditor = true;
      # 26.05 defaults: no python3/ruby providers (LazyVim and jupytext.vim don't
      # use them). Check with :checkhealth provider if a plugin ever needs one.
      withPython3 = false;
      withRuby = false;
    };
    xdg.configFile."nvim".source = ../../../dotfiles/nvim;

    # Zellij — raw KDL config
    programs.zellij.enable = true;
    xdg.configFile."zellij/config.kdl".source = ../../../dotfiles/zellij/config.kdl;

    # Herdr — link only config.toml: herdr writes logs, sockets and session
    # state into ~/.config/herdr, so the directory itself must stay writable.
    xdg.configFile."herdr/config.toml".source = ../../../dotfiles/herdr/config.toml;

    # Herdr plugins are registered with `herdr plugin link`, which records an
    # absolute path in ~/.config/herdr/plugins.json. Point it at the repo checkout
    # rather than the store, so the path survives rebuilds and script edits take
    # effect without one.
    home.activation.herdrPlugins = lib.mkIf (cfg.repoPath != null) (lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      plugin="${cfg.repoPath}/dotfiles/herdr-plugins/worktrunk"
      if [ -f "$plugin/herdr-plugin.toml" ] \
        && ! ${pkgs.gnugrep}/bin/grep -qs '"jjmachan.worktrunk"' "${config.xdg.configHome}/herdr/plugins.json"; then
        run ${herdr}/bin/herdr plugin link "$plugin" \
          || warnEcho "herdr: could not link the worktrunk plugin; run: herdr plugin link $plugin"
      fi
    '');

    # A core started before this switch keeps running its old binary. Asking
    # the new hc for its own version restarts an older running core the
    # planned way (terminals keep running; the next hc call starts the new
    # binary) and does nothing when none is running or it's already current.
    home.activation.herdrCoreRestart = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${pkgs.herdr-core}/bin/hc update --version ${pkgs.herdr-core.version} >/dev/null \
        || warnEcho "herdr-core: could not restart the running core; run: hc server restart"
    '';

    # Helper scripts: herdr-jump (prefix+j popup), wt-clone / wt-init (worktrunk
    # bare-repo layout), alfred (post to work Slack as the Alfred bot)
    home.file.".local/bin" = {
      source = ../../../dotfiles/bin;
      recursive = true;
    };
    home.sessionPath = [ "$HOME/.local/bin" ];

    # Claude Code's alfred skill: agents message Slack as Alfred, never as you
    # (docs/alfred.md). Only this skill; the rest of ~/.claude/skills is
    # managed elsewhere.
    home.file.".claude/skills/alfred".source = ../../../dotfiles/claude/skills/alfred;

    # Skills kept in the Home Repo (~/workspace/personal/skills). Linked to the
    # checkout, not copied into the store, so edits there apply without a
    # rebuild. Add one line per skill.
    home.file.".claude/skills/decision-board" = lib.mkIf (cfg.homeRepoPath != null) {
      source = config.lib.file.mkOutOfStoreSymlink "${cfg.homeRepoPath}/skills/decision-board";
    };

    # Zsh
    programs.zsh = {
      enable = true;

      oh-my-zsh = {
        enable = true;
        plugins = [ "git" "docker" "vi-mode" "kubectl" ];
        extraConfig = ''
          DISABLE_AUTO_TITLE="true"
        '';
      };

      shellAliases = {
        dc = "docker compose";
        dk = "docker";
        zshconfig = "nvim ~/.zshrc";
        clauded = "claude --dangerously-skip-permissions";
        cld = "claude --dangerously-skip-permissions";
        feynman = "CLAUDE_CONFIG_DIR=~/.feynman claude";
        wsc = "wt switch --create --execute=claude";  # worktree + agent in one go
        wtm = "wt -C main";                           # run wt from a bare-repo parent
      };

      initContent = lib.mkMerge [
        (lib.mkBefore ''
          # Powerlevel10k instant prompt
          if [[ -r "''${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-''${(%):-%n}.zsh" ]]; then
            source "''${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-''${(%):-%n}.zsh"
          fi
        '')
        ''
          # Powerlevel10k theme
          source ${pkgs.zsh-powerlevel10k}/share/zsh-powerlevel10k/powerlevel10k.zsh-theme

          # Source p10k config
          [[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh

          # Zoxide
          eval "$(zoxide init zsh)"

          # Auto-activate flake.nix devShells via direnv
          auto_flake_envrc() {
            if [[ -f "$PWD/flake.nix" && ! -f "$PWD/.envrc" ]]; then
              echo -e "source_up\nuse flake" > "$PWD/.envrc"
              direnv allow "$PWD"
            fi
          }
          chpwd_functions+=(auto_flake_envrc)
        ''
      ];
    };

    home.file.".p10k.zsh".source = ../../../dotfiles/zsh/.p10k.zsh;

    # fzf — fuzzy finder with shell integration (Ctrl+R history, Ctrl+T files, Alt+C dirs)
    programs.fzf = {
      enable = true;
      enableZshIntegration = true;
    };

    # Worktrunk — git worktree management for parallel AI agents
    # home-manager ships this module since 26.11, so worktrunk's own module is
    # no longer imported (two modules can't declare the same option). The
    # binary still comes from worktrunk's flake, like dev-tools, not nixpkgs.
    programs.worktrunk = {
      enable = true;
      package = inputs.worktrunk.packages.${pkgs.stdenv.hostPlatform.system}.default;
      enableZshIntegration = true;
    };

    # Direnv — auto-load environment variables per directory, with nix-direnv for flake support.
    # .env files load everywhere; each one still needs `direnv allow` once.
    programs.direnv = {
      enable = true;
      nix-direnv.enable = true;
      config.global.load_dotenv = true; # folders with only a .env
      stdlib = "dotenv_if_exists"; # direnvrc: folders with an .envrc load their .env too
    };

    # nh — nicer nix CLI (`nh os switch`, `nh home switch`) with a diff before
    # each switch; NH_FLAKE points it at this repo when there's a checkout.
    programs.nh = {
      enable = true;
      flake = lib.mkIf (cfg.repoPath != null) cfg.repoPath;
    };

    programs.gh = {
      enable = true;
      gitCredentialHelper.enable = true;
      settings.aliases.co = "pr checkout";
    };

    programs.git = {
      enable = true;
      lfs.enable = true;
      ignores = [ ".env" ".envrc" ".direnv" "**/.claude/settings.local.json" ];
      settings = {
        user = {
          name = "jjmachan";
          email = "jamesjithin97@gmail.com";
        };
        init.defaultBranch = "main";
      };
    };
  };
}
