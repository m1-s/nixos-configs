{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
let
  inherit (config.theme) dark;

  # Diffs are rendered with syntax highlighting, which paints comments in a mid
  # grey. Against the dark theme's diff backgrounds that grey only reaches a
  # contrast ratio of 1.5:1, so the backgrounds are darkened here. The syntax
  # colors are not part of the theme and cannot be adjusted. The light base
  # needs no such correction, so it keeps the stock diff colors.
  diffTheme = {
    name = "Sweet diff";
    base = if dark then "dark" else "light";
    overrides = lib.optionalAttrs dark {
      diffAdded = "rgb(20,52,25)";
      diffAddedDimmed = "rgb(34,44,36)";
      diffAddedWord = "rgb(40,110,64)";
      diffRemoved = "rgb(60,24,30)";
      diffRemovedDimmed = "rgb(48,34,36)";
      diffRemovedWord = "rgb(148,64,80)";
    };
  };

  statuslineScript = pkgs.writeShellScript "claude-statusline" ''
    input=$(cat)

    cwd=$(echo "$input" | ${pkgs.jq}/bin/jq -r '.workspace.current_dir // .cwd // empty')
    [ -z "$cwd" ] && cwd=$(pwd)

    # Shorten home directory to ~
    cwd="''${cwd/#$HOME/~}"

    model=$(echo "$input" | ${pkgs.jq}/bin/jq -r '.model.display_name // empty')

    # Context usage
    used=$(echo "$input" | ${pkgs.jq}/bin/jq -r '.context_window.used_percentage // empty')
    if [ -n "$used" ]; then
      ctx_str=$(printf "ctx:%.0f%%" "$used")
    else
      ctx_str=""
    fi

    # Git branch (skip optional locks so we never block)
    branch=$(GIT_OPTIONAL_LOCKS=0 ${pkgs.git}/bin/git -C "''${cwd/#\~/$HOME}" symbolic-ref --short HEAD 2>/dev/null || true)

    # Build the line
    line=""

    # directory segment
    line="''${line}$(printf '\033[0;36m')''${cwd}$(printf '\033[0m')"

    # git branch segment
    if [ -n "$branch" ]; then
      line="''${line} $(printf '\033[0;33m')''${branch}$(printf '\033[0m')"
    fi

    # model segment
    if [ -n "$model" ]; then
      line="''${line} $(printf '\033[0;35m')''${model}$(printf '\033[0m')"
    fi

    # context segment
    if [ -n "$ctx_str" ]; then
      line="''${line} $(printf '\033[0;32m')''${ctx_str}$(printf '\033[0m')"
    fi

    printf '%s' "$line"
  '';

  # claude no longer animates its terminal title under a multiplexer, so tmux
  # cannot read the thinking state off pane_title. Publish it as a per-pane
  # option instead, which home-manager/tmux.nix colors the window name by.
  tmuxStateScript = pkgs.writeShellScript "claude-tmux-state" ''
    [ -n "''${TMUX:-}" ] && [ -n "''${TMUX_PANE:-}" ] || exit 0

    if [ "$1" = busy ]; then
      ${pkgs.tmux}/bin/tmux set-option -p -t "$TMUX_PANE" @claude_busy 1 2>/dev/null || true
    else
      ${pkgs.tmux}/bin/tmux set-option -pu -t "$TMUX_PANE" @claude_busy 2>/dev/null || true
    fi
  '';

  tmuxStateHook = state: [
    {
      hooks = [
        {
          type = "command";
          command = "${tmuxStateScript} ${state}";
        }
      ];
    }
  ];
in
{
  programs.zsh.initContent = lib.mkOrder 551 ''
    claude() {
      if [ -f flake.nix ] && [ -z "$IN_NIX_SHELL" ] && nix develop --quiet --command true >/dev/null 2>&1; then
        nix develop --quiet --command claude --dangerously-skip-permissions "$@"
      else
        command claude --dangerously-skip-permissions "$@"
      fi
    }
  '';

  home.file.".claude/themes/sweet-diff.json".text = builtins.toJSON diffTheme;

  programs.claude-code = {
    enable = true;
    package = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.claude-code;

    context = ''
      ## General

      - When creating PRs, do not include a test plan.
      - PR descriptions are a short changelog: concise bullet points, one per
        change. No prose sections, no summary paragraph.
      - A PR description is a work product, not a reply to me. Brevity rules
        from the active output style govern your responses in the terminal and
        never apply to it. Nothing below is decoration to be trimmed for
        concision.
      - Screenshots explain a change better than any text ever could. That is
        the whole point of the rule below: a reviewer sees the effect instead
        of reading your claim about it. Prose is the fallback, never the
        substitute.
      - Whenever a change can be shown in the running app, its PR description
        MUST include screenshots. This is not limited to UI work: a logical
        change qualifies the moment its effect is observable on screen —
        different output, a flow that now completes, an error that no longer
        appears, a value that is now correct. Ask "could I photograph the
        difference?", and if yes, screenshots are required content. Never omit
        them, and never substitute a prose description of the change. Upload
        them with `gh pr edit --attach './after.png#alt text'`, which rewrites
        a matching reference in the body to the uploaded asset. Lay out
        before/after screenshots side by side, in a two-column markdown table
        with "Before" and "After" headers. That table is required structure, so build it even
        when a table would otherwise look excessive. If the before state is
        genuinely unreachable, include the after shot alone and say in one line
        why there is no before.
      - When a change has nothing observable to photograph, never say so in the
        PR. Omit any mention of screenshots.
      - Before updating a PR description (e.g. inserting screenshots), fetch its
        current body first — I may have edited it meanwhile. Edit on top of that
        state, never overwrite my changes.
      - A PR that builds on another unmerged PR must always be marked as
        stacked. Create and manage it with `gh stack`, never with a plain
        `gh pr create` against the parent branch.
      - gh extensions are installed declaratively in home-manager/gh.nix. Never
        run `gh extension install`; if an extension is missing, add it there.
      - After creating a PR, watch the CI status with gh pr --watch --fail-fast.
        If it fails, create a fix, amend & force push it until the CI succeeds.
      - When watching a CI run and it exits immediately after the push, the
        branch most likely conflicts with master. Rebase on master, force push
        and watch the new run.
      - When watching CI, wait until checks are registered. If `gh pr checks`
        reports 'no checks reported', retry for up to 2 minutes before treating
        it as a result.
      - Never skip pre-commit hooks (`--no-verify`). Fix the hlint/format errors
        instead.
      - You have the current git worktree to yourself, but other agents may be
        working in sibling worktrees of the same repository at the same time.
        Only the working tree and index are per-worktree; the stash, branches,
        tags, reflog and config are shared. So `git stash` is unreliable —
        another agent can pop or drop your entry. Commit to your own branch
        instead of stashing, leave branches you do not own alone, and never run
        `git gc` or `git worktree prune`.
      - Never mention claude code when creating PRs or commit messages.
      - Never write comments on PRs without explicit consent.
      - Never mention estimated implementation time durations.
      - Never ssh into a remote host unless I explicitly allow it in the current
        session. A previous session's permission does not carry over.

      ## Nix

      - You are on a NixOS host. Tools that are not installed can be run with
        `nix run nixpkgs#<tool>`, or made available in a temporary dev shell
        with `nix-shell -p <tool>`.
      - To build on a remote machine, use `nbr <machine> <flake-ref>` (nix build remote).
        Example: `nbr myMachine .#foo`
      - In a flake repo you are always started inside its dev shell, so its
        tools are already on PATH. Never wrap commands in `nix develop` or
        `nix-shell` for them, and do not start a dev shell yourself.

      ## Coding

      - Commit messages: Start with the affected code/file/business-topic (e.g., "login: ..."), not the change type (e.g., "refactor: ...").
      - Never run a project's full test suite since that takes a long time.
        Instead, only run the tests that are directly connected to the
        change/refactoring you made.
      - Skip tests altogether when a change only touches comments: there is no
        behaviour to verify. Same for other non-code edits such as
        documentation or formatting. Run tests as soon as any executable line
        is involved, however small.
      - Prefer vertically structured code: organize code by feature/domain
        (everything for one feature lives together as a self-contained slice)
        rather than horizontally by technical layer (controllers, services,
        models in separate trees).
      - Never add comments when generating new code. Exception: doc comments in
        the language's standard documentation format (Haddock, rustdoc, JSDoc,
        docstrings, godoc, …) in the standard places — above modules, above
        top-level functions and on data type fields/constructors.
      - Keep comments extremely concise and sacrifice grammar for sake of
        concision.
    '';

    skills = {
      grill-me = ''
        ---
        name: grill-me
        description: Interview the user relentlessly about a plan or design until reaching shared understanding, resolving each branch of the decision tree. Use when user wants to stress-test a plan, get grilled on their design, or mentions "grill me".
        ---

        Interview me relentlessly about every aspect of this plan until we reach a shared understanding. Walk down each branch of the design tree, resolving dependencies between decisions one-by-one. For each question, provide your recommended answer.

        Ask the questions one at a time.

        If a question can be answered by exploring the codebase, explore the codebase instead.
      '';

      github-pr-review = "${inputs.claude-git-pr-skill}/github-pr-review/skills/github-pr-review/SKILL.md";

      payroll-report = ''
        ---
        name: payroll-report
        description: Monthly payroll report for Deel — daily hours worked from watson, each with the most significant contribution from my GitHub PRs that day. Use when I ask for my payroll/Deel report, monthly hours, or worked hours per day with what I did.
        argument-hint: "[FROM TO as YYYY-MM-DD]"
        ---

        Build my monthly payroll report: one row per day worked, with hours from
        watson and the most significant contribution from my GitHub PRs.

        ## Period

        Use the `FROM TO` dates from the arguments if given. Otherwise the pay
        period runs from the 26th to the 25th: TO is the 25th of the current
        month if today is the 25th or later, else the 25th of the previous
        month; FROM is the 26th of the month before TO. State the period used.

        ## Hours

        Run `watson status`. If a frame is running inside the period, say so —
        it is not counted.

        Per-day minutes, rounded to the nearest minute (Deel takes whole
        minutes, so rounding each day keeps the total within a minute or two
        of watson's):

        ```sh
        watson log --from "$FROM" --to "$TO" --json | jq -r '
          def secs: sub("[+-][0-9]{2}:[0-9]{2}$"; "Z") | fromdate;
          map({d: .start[0:10], s: ((.stop|secs) - (.start|secs)), start, stop, project})
          | (.[] | select(.start[0:10] != .stop[0:10]) | "CROSS-MIDNIGHT\t\(.start)\t\(.stop)"),
            (group_by(.d)[] | "\(.[0].d)\t\(map(.s)|add/60|round)\t\(map(.project)|unique|join(","))"),
            "TOTAL_MIN\t\(group_by(.d) | map(map(.s)|add/60|round) | add)"'
        ```

        A day's hours are the sum of the frames that start on that day. Show
        hours as H:MM.

        ## PRs

        ```sh
        gh search prs --author @me --created "$(date -d "$FROM -1 day" +%F)..$(date -d "$TO +1 day" +%F)" \
          --limit 1000 --json repository,number,title,createdAt,state \
          | jq -r --arg from "$FROM" --arg to "$TO" '.[]
              | (.createdAt | fromdate | localtime | strftime("%Y-%m-%d")) as $d
              | select($d >= $from and $d <= $to)
              | "\($d)\t\(.state)\t\(.repository.name)#\(.number)\t\(.title)"' | sort
        ```

        Never use a small `--limit`: search silently truncates. Days are
        assigned by local time, not UTC.

        For a worked day with no PR opened, check
        `gh search prs --reviewed-by @me --updated <day>` for reviews, and say
        the entry comes from a review.

        ## Output

        A markdown table: `Date | Hours | Most significant contribution`.
        Date as `Mon 26 Oct`. The contribution is one short line in plain
        words a payroll reader understands, naming the feature or fix and
        citing PRs as `<repo>#<n>`. Group related PRs into one line; prefer
        shipped features and fixes over CI, test and chore PRs; skip PRs closed
        without merging unless nothing else exists that day.

        Below the table:
        - Total as H:MM and as decimal hours (2 decimals), from the summed
          rounded minutes — the figure to enter in Deel. Also give
          `watson report --from "$FROM" --to "$TO" -G` total for reference.
        - Flag: frames crossing midnight (and PRs opened after midnight that
          belong to that session), days with PRs but no watson hours, worked
          days with no PR activity.
        - Note that the choice of contribution per day is a judgment call.
      '';
    };

    settings = {
      env = {
        CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS = "1";
        CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY = "1";
      };
      alwaysThinkingEnabled = true;
      idleCompaction = false;
      syncClaudeAiSkills = false;
      outputStyle = "Concise";
      theme = "custom:sweet-diff";
      tui = "fullscreen";
      skipDangerousModePermissionPrompt = true;
      statusLine = {
        type = "command";
        command = "bash ${statuslineScript}";
      };
      hooks = {
        UserPromptSubmit = tmuxStateHook "busy";
        Stop = tmuxStateHook "idle";
        Notification = tmuxStateHook "idle";
        SessionStart = tmuxStateHook "idle";
        SessionEnd = tmuxStateHook "idle";
      };
      attribution = {
        commit = "";
        pr = "";
      };
    };
  };
}
