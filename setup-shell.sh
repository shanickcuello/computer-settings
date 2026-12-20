#!/usr/bin/env bash
#
# setup-shell.sh — Reproduces the Omarchy terminal setup on any machine.
#
# Supported: Arch Linux (pacman), Debian/Ubuntu (apt) and macOS (Homebrew).
#
#   • same aliases        (eza, zoxide cd, git, tmux/herdr, agents, ...)
#   • same commands       (all the shell functions: layouts, rsync watchers,
#                          ssh reconnect, drives, worktrees, compression, ...)
#   • same colors         (starship "cyan" prompt + the dark/amber theme
#                          applied to alacritty, foot, ghostty and kitty)
#   • same readline       (history search, completion, visible stats, ...)
#
# Safe to re-run: existing files are backed up before being overwritten.
#
# Usage:
#   chmod +x setup-shell.sh
#   ./setup-shell.sh
#

set -uo pipefail

# ---------------------------------------------------------------------------
# Theme palette (from Omarchy's current theme)
# ---------------------------------------------------------------------------
BG="#121212"
FG="#bebebe"
ACCENT="#e68e0d"

C_DIM=$'\033[2m'; C_OFF=$'\033[0m'
C_OK=$'\033[1;32m'; C_WARN=$'\033[1;33m'; C_ERR=$'\033[1;31m'; C_TITLE=$'\033[1;36m'
if [[ -n "${NO_COLOR:-}" ]]; then C_DIM=; C_OFF=; C_OK=; C_WARN=; C_ERR=; C_TITLE=; fi

CONFIG_DIR="$HOME/.config"
BASH_DIR="$CONFIG_DIR/bash"
OS_NAME="$(uname -s)"
IS_MAC=0; [[ "$OS_NAME" == "Darwin" ]] && IS_MAC=1

step()   { printf '%s==>%s %s\n' "$C_TITLE" "$C_OFF" "$*"; }
ok()     { printf '%s  ✓ %s%s\n' "$C_OK" "$*" "$C_OFF"; }
warn()   { printf '%s  ! %s%s\n' "$C_WARN" "$*" "$C_OFF"; }
fail()   { printf '%s  ✗ %s%s\n' "$C_ERR" "$*" "$C_OFF"; }
note()   { printf '%s     %s%s\n' "$C_DIM" "$*" "$C_OFF"; }

backup() { # backup <path>
  [[ -e "$1" && ! -L "$1" ]] && cp -a "$1" "$1.bak.$(date +%s)" && note "backed up $1"
}

ensure_dir() { mkdir -p "$1"; }
have() { command -v "$1" >/dev/null 2>&1; }

# ---------------------------------------------------------------------------
# 1. Package installation
# ---------------------------------------------------------------------------
detect_pm() {
  if   have pacman; then echo pacman
  elif have apt-get; then echo apt
  elif have dnf;     then echo dnf
  elif have brew;    then echo brew
  else echo none
  fi
}

# eza is absent from older Debian/Ubuntu releases — use the official deb repo.
install_eza() {
  have eza && return 0
  note "installing eza"
  if have cargo; then cargo install eza 2>/dev/null && return 0; fi
  if have apt-get && have curl && have gpg; then
    sudo mkdir -p /etc/apt/keyrings
    curl -fsSL https://raw.githubusercontent.com/eza-community/eza/main/deb.asc \
      | sudo gpg --dearmor -o /etc/apt/keyrings/gierens.gpg 2>/dev/null || return 1
    echo "deb [signed-by=/etc/apt/keyrings/gierens.gpg] http://deb.gierens.de stable main" \
      | sudo tee /etc/apt/sources.list.d/gierens.list >/dev/null
    sudo chmod 644 /etc/apt/keyrings/gierens.gpg /etc/apt/sources.list.d/gierens.list
    sudo apt-get update -y && sudo apt-get install -y eza 2>/dev/null && return 0
  fi
  warn "eza not installed (install manually)"
  return 1
}

# gum is not in Debian/Ubuntu stable — fall back to `go install`.
install_gum() {
  have gum && return 0
  note "installing gum"
  if have go; then go install github.com/charmbracelet/gum@latest 2>/dev/null && return 0; fi
  warn "gum not installed (optional; only the \`gd\` helper uses it)"
  note "install manually: go install github.com/charmbracelet/gum@latest"
  return 1
}

install_deps() {
  local pm; pm=$(detect_pm)
  step "Installing shell tools (package manager: ${pm:-none}, OS: $OS_NAME)"

  case "$pm" in
    pacman)
      sudo pacman -Sy --needed --noconfirm \
        git tmux fzf ripgrep jq bash-completion \
        eza zoxide bat starship fd gum 2>/dev/null \
        || warn "some pacman packages failed"
      ;;
    apt)
      sudo apt-get update -y
      sudo apt-get install -y \
        git tmux fzf ripgrep jq bash-completion \
        eza zoxide bat fd-find 2>/dev/null \
        || warn "some apt packages failed"
      install_eza
      ;;
    dnf)
      sudo dnf install -y \
        git tmux fzf ripgrep jq bash-completion \
        eza zoxide bat starship fd-find gum 2>/dev/null \
        || warn "some dnf packages failed"
      ;;
    brew)
      brew install \
        git tmux fzf ripgrep jq bash-completion@2 \
        eza zoxide bat starship fd gum bash fswatch 2>/dev/null \
        || warn "some brew installs failed"
      ;;
    *)
      warn "no supported package manager detected — skipping package installs"
      ;;
  esac

  # Canonical installers as fallback (work on all platforms)
  if ! have starship && have curl; then
    note "installing starship"
    curl -sS https://starship.rs/install.sh | sh -s -- -y 2>/dev/null || warn "starship install failed"
  fi
  if ! have zoxide && have curl; then
    note "installing zoxide"
    curl -sSfL https://raw.githubusercontent.com/ajeetdsouza/zoxide/main/install.sh | sh 2>/dev/null || warn "zoxide install failed"
  fi
  if ! have mise && have curl; then
    note "installing mise"
    curl https://mise.run | sh 2>/dev/null || warn "mise install failed"
  fi
  if ! have gum; then install_gum; fi

  # Debian/Ubuntu ship `bat` as `batcat` and `fd` as `fdfind`; create shims.
  ensure_dir "$HOME/.local/bin"
  if ! have bat && have batcat; then ln -sf "$(command -v batcat)" "$HOME/.local/bin/bat"; fi
  if ! have fd  && have fdfind; then ln -sf "$(command -v fdfind)" "$HOME/.local/bin/fd"; fi

  # Nerd Font — required for the eza/ff icons (ls --icons).
  if [[ "$pm" == "pacman" ]]; then
    sudo pacman -Sy --needed --noconfirm ttf-jetbrains-mono-nerd 2>/dev/null || true
  elif [[ "$pm" == "brew" ]]; then
    brew install --cask font-jetbrains-mono-nerd-font 2>/dev/null \
      || warn "font-jetbrains-mono-nerd-font cask failed — install manually and select it in your terminal"
  fi
}

# macOS ships bash 3.2 (too old) and defaults to zsh — guide a one-time switch
# so every new terminal opens Homebrew bash directly (no `exec bash` needed).
check_shell() {
  [[ $IS_MAC -eq 0 ]] && return 0

  local brew_bash=""
  have brew && brew_bash="$(brew --prefix 2>/dev/null)/bin/bash"

  local needs_switch=0
  if [[ -z $brew_bash ]]; then
    needs_switch=1
  elif [[ "${SHELL:-}" != "$brew_bash" ]]; then
    needs_switch=1
  elif (( BASH_VERSINFO[0] < 4 )); then
    needs_switch=1
  fi

  if (( needs_switch )); then
    warn "Login shell is '${SHELL:-unknown}'. This config needs Homebrew bash."
    if [[ -n $brew_bash ]]; then
      note "One-time switch (then every new terminal opens it directly):"
      note "  sudo sh -c 'echo \"$brew_bash\" >> /etc/shells'"
      note "  chsh -s \"$brew_bash\""
    else
      note "Install Homebrew first, then re-run this script."
    fi
    note "After chsh, open a new terminal and check with: echo \$BASH_VERSION"
  fi
}

# ---------------------------------------------------------------------------
# 2. starship prompt (the "cyan" look)
# ---------------------------------------------------------------------------
write_starship() {
  step "Writing starship prompt config"
  backup "$CONFIG_DIR/starship.toml"
  ensure_dir "$CONFIG_DIR"
  cat <<'EOF' > "$CONFIG_DIR/starship.toml"
add_newline = true
command_timeout = 200
format = "[$directory$git_branch$git_status]($style)$character"

[character]
error_symbol = "[✗](bold cyan)"
success_symbol = "[❯](bold cyan)"

[directory]
truncation_length = 2
truncation_symbol = "…/"
repo_root_style = "bold cyan"
repo_root_format = "[$repo_root]($repo_root_style)[$path]($style)[$read_only]($read_only_style) "

[git_branch]
format = "[$branch]($style) "
style = "italic cyan"

[git_status]
format     = '[$all_status]($style)'
style      = "cyan"
ahead      = "⇡${count} "
diverged   = "⇕⇡${ahead_count}⇣${behind_count} "
behind     = "⇣${count} "
conflicted = " "
up_to_date = " "
untracked  = "? "
modified   = " "
stashed    = ""
staged     = ""
renamed    = ""
deleted    = ""
EOF
  ok "starship.toml"
}

# ---------------------------------------------------------------------------
# 3. bash aliases (verbatim from Omarchy)
# ---------------------------------------------------------------------------
write_aliases() {
  step "Writing bash aliases"
  ensure_dir "$BASH_DIR"
  cat <<'EOF' > "$BASH_DIR/aliases.sh"
# File system
if command -v eza &> /dev/null; then
  alias ls='eza -lh --group-directories-first --icons=auto'
  alias lsa='ls -a'
  alias lt='eza --tree --level=2 --long --icons --git'
  alias lta='lt -a'
fi

if [[ "$TERM" == "xterm-kitty" ]]; then
  alias ff="fzf --preview 'case \$(file --mime-type -b {}) in image/*) kitty icat --clear --transfer-mode=memory --stdin=no --place=\${FZF_PREVIEW_COLUMNS}x\${FZF_PREVIEW_LINES}@0x0 {} ;; *) bat --style=numbers --color=always {} ;; esac'"
else
  alias ff="fzf --preview 'bat --style=numbers --color=always {}'"
fi
alias eff='$EDITOR "$(ff)"'
sff() { if [ $# -eq 0 ]; then echo "Usage: sff <destination> (e.g. sff host:/tmp/)"; return 1; fi; local file; file=$(find . -type f -printf '%T@\t%p\n' | sort -rn | cut -f2- | ff) && [ -n "$file" ] && scp "$file" "$1"; }

if command -v zoxide &> /dev/null; then
  alias cd="zd"
  zd() {
    if (( $# == 0 )); then
      builtin cd ~ || return
    elif [[ -d $1 ]]; then
      builtin cd "$1" || return
    else
      if ! z "$@"; then
        echo "Error: Directory not found"
        return 1
      fi

      printf "\U000F17A9 "
      pwd
    fi
  }
fi

open() (
  xdg-open "$@" >/dev/null 2>&1 &
)

# Directories
alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'

# Tools
alias a='omarchy-agent --inline'
alias c='opencode --auto'
alias cx='printf "\033[2J\033[3J\033[H" && claude --permission-mode auto'
alias cy='codex --approve-for-me'
alias d='docker'
alias r='rails'
alias t='tmux attach || tmux new -s Work'
alias h='herdr'
alias ic='tdl c'
alias ix='tdl cx'
alias icx='tdl c cx'
alias mup='MISE_MINIMUM_RELEASE_AGE=0 mise up'
n() { if [ "$#" -eq 0 ]; then command nvim . ; else command nvim "$@"; fi; }

# Git
alias g='git'
alias gcm='git commit -m'
alias gcam='git commit -a -m'
alias gcad='git commit -a --amend'
EOF
  ok "aliases.sh"
}

# ---------------------------------------------------------------------------
# 4. shell functions (verbatim from Omarchy fns/, split by platform)
# ---------------------------------------------------------------------------
write_functions() {
  step "Writing shell functions"
  ensure_dir "$BASH_DIR"

  # --- common to every platform ---
  cat <<'EOF' > "$BASH_DIR/functions.sh"
# Compression
compress() { tar -czf "${1%/}.tar.gz" "${1%/}"; }
alias decompress="tar -xzf"

# Echo a split ratio as a float
_herdr_ratio() {
  awk -v a="$1" -v b="$2" 'BEGIN { printf "%.4f", a / b }'
}

# Split a herdr pane and echo the id of the new pane
_herdr_split() {
  herdr pane split "$1" --direction "$2" --ratio "$3" --cwd "$4" --no-focus |
    jq -r '.result.pane.pane_id'
}

# Herdr Dev Layout: editor, ai, terminal
hdl() {
  [[ -z $1 ]] && { echo "Usage: hdl <c|cx|codex|other_ai> [<second_ai>]"; return 1; }
  [[ -z $HERDR_PANE_ID ]] && { echo "You must start herdr to use hdl."; return 1; }

  local current_dir="${PWD}"
  local editor_pane ai_pane ai2_pane
  local ai="$1"
  local ai2="${2:-}"

  editor_pane="$HERDR_PANE_ID"
  herdr tab rename "$HERDR_TAB_ID" "$(basename "$current_dir")" >/dev/null

  _herdr_split "$editor_pane" down 0.85 "$current_dir" >/dev/null
  ai_pane=$(_herdr_split "$editor_pane" right 0.7 "$current_dir")

  if [[ -n $ai2 ]]; then
    ai2_pane=$(_herdr_split "$ai_pane" down 0.5 "$current_dir")
    herdr pane run "$ai2_pane" "$ai2" >/dev/null
  fi

  herdr pane run "$ai_pane" "$ai" >/dev/null
  herdr pane run "$editor_pane" "$EDITOR ." >/dev/null
}

# Herdr Dev Square: editor, diff watch, terminal, opencode
hds() {
  [[ -n $1 ]] && { echo "Usage: hds"; return 1; }
  [[ -z $HERDR_PANE_ID ]] && { echo "You must start herdr to use hds."; return 1; }

  local current_dir="${PWD}"
  local editor_pane diff_pane terminal_pane opencode_pane

  editor_pane="$HERDR_PANE_ID"
  herdr tab rename "$HERDR_TAB_ID" "$(basename "$current_dir")" >/dev/null

  terminal_pane=$(_herdr_split "$editor_pane" down 0.5 "$current_dir")
  diff_pane=$(_herdr_split "$editor_pane" right 0.5 "$current_dir")
  opencode_pane=$(_herdr_split "$terminal_pane" right 0.5 "$current_dir")

  herdr pane run "$editor_pane" "nvim ." >/dev/null
  herdr pane run "$diff_pane" "hunk diff --watch" >/dev/null
  herdr pane run "$opencode_pane" "opencode" >/dev/null
}

# Multiple hdl tabs, one per subdirectory
hdlm() {
  [[ -z $1 ]] && { echo "Usage: hdlm <c|cx|codex|other_ai> [<second_ai>]"; return 1; }
  [[ -z $HERDR_PANE_ID ]] && { echo "You must start herdr to use hdlm."; return 1; }

  local ai="$1"
  local ai2="${2:-}"
  local base_dir="$PWD"
  local first=true
  local hdl_command

  herdr workspace rename "$HERDR_WORKSPACE_ID" "$(basename "$base_dir")" >/dev/null

  for dir in "$base_dir"/*/; do
    [[ -d $dir ]] || continue
    local dirpath="${dir%/}"

    printf -v hdl_command 'hdl %q' "$ai"
    [[ -n $ai2 ]] && printf -v hdl_command '%s %q' "$hdl_command" "$ai2"

    if $first; then
      printf -v hdl_command 'cd %q && %s' "$dirpath" "$hdl_command"
      herdr pane run "$HERDR_PANE_ID" "$hdl_command" >/dev/null
      first=false
    else
      local pane_id
      pane_id=$(herdr tab create --workspace "$HERDR_WORKSPACE_ID" --cwd "$dirpath" --no-focus |
        jq -r '.result.root_pane.pane_id')
      herdr pane run "$pane_id" "$hdl_command" >/dev/null
    fi
  done
}

# Multi-pane swarm: same command in every pane
hsl() {
  [[ -z $1 || -z $2 ]] && { echo "Usage: hsl <pane_count> <command>"; return 1; }
  [[ -z $HERDR_PANE_ID ]] && { echo "You must start herdr to use hsl."; return 1; }

  local count="$1"
  local cmd="$2"
  local current_dir="${PWD}"
  local -a columns panes

  herdr tab rename "$HERDR_TAB_ID" "$(basename "$current_dir")" >/dev/null

  local cols=1
  while (( cols * cols < count )); do ((cols++)); done

  columns=("$HERDR_PANE_ID")
  local k
  for (( k = 1; k < cols; k++ )); do
    columns+=("$(_herdr_split "${columns[-1]}" right "$(_herdr_ratio 1 $((cols - k + 1)))" "$current_dir")")
  done

  local col index rows j last
  for (( index = 0; index < cols; index++ )); do
    col="${columns[index]}"
    rows=$(( count / cols ))
    (( index < count % cols )) && (( rows++ ))
    panes+=("$col")
    last="$col"
    for (( j = 1; j < rows; j++ )); do
      last=$(_herdr_split "$last" down "$(_herdr_ratio 1 $((rows - j + 1)))" "$current_dir")
      panes+=("$last")
    done
  done

  local pane
  for pane in "${panes[@]}"; do
    herdr pane run "$pane" "$cmd" >/dev/null
  done
}

# SSH port forwarding
fip() {
  (( $# < 2 )) && echo "Usage: fip <host> <port1> [port2] ..." && return 1
  local host="$1"
  shift
  for port in "$@"; do
    ssh -f -N -L "${port}:localhost:${port}" "$host" && echo "Forwarding localhost:$port -> $host:$port"
  done
}

dip() {
  (( $# == 0 )) && echo "Usage: dip <port1> [port2] ..." && return 1
  for port in "$@"; do
    pkill -f "ssh.*-L ${port}:localhost:${port}" && echo "Stopped forwarding port $port" || echo "No forwarding on port $port"
  done
}

lip() {
  pgrep -af "ssh.*-L [0-9]+:localhost:[0-9]+" || echo "No active forwards"
}

# Wrap ssh to clean up the terminal and reconnect when a connection drops.
ssh() {
  local rc started

  started=$SECONDS
  command ssh "$@"
  rc=$?

  [[ -t 1 ]] || return $rc
  _ssh_disarm

  if (( rc != 255 )) || [[ ! -t 0 ]] || ! _ssh_interactive "$@" ||
    (( SECONDS - started < 30 )); then
    return $rc
  fi

  (
    while true; do
      echo "Connection lost. Reconnecting (Ctrl-C to stop)..."
      sleep 2
      command ssh "$@"
      rc=$?
      _ssh_disarm
      (( rc != 255 )) && exit $rc
    done
  )
}

_ssh_disarm() {
  printf '\e[?1000l\e[?1002l\e[?1003l\e[?1006l\e[?1004l\e[?1049l\e[?25h'
}

_ssh_interactive() {
  local value_opts="BbcDEeFIiJLlmOoPpQRSWw"
  local argv=("$@") arg letters i dest="" opts_done=""

  while (($#)); do
    arg="$1"
    shift

    if [[ -z $opts_done && $arg == "--" ]]; then
      opts_done=1
    elif [[ -z $opts_done && $arg == -?* ]]; then
      letters="${arg#-}"
      for ((i = 0; i < ${#letters}; i++)); do
        if [[ $value_opts == *"${letters:i:1}"* ]]; then
          (( i == ${#letters} - 1 )) && shift
          break
        fi
      done
    elif [[ -z $dest ]]; then
      dest="$arg"
    else
      return 1
    fi
  done

  [[ -n $dest ]] || return 1

  local resolved
  resolved=$(command ssh -G "${argv[@]}" 2>/dev/null) || return 1
  ! grep -i '^remotecommand ' <<<"$resolved" | grep -qvi '^remotecommand none$'
}

# Tmux Dev Layout: editor, ai, terminal
tdl() {
  [[ -z $1 ]] && { echo "Usage: tdl <c|cx|codex|other_ai> [<second_ai>]"; return 1; }
  [[ -z $TMUX ]] && { echo "You must start tmux to use tdl."; return 1; }

  local current_dir="${PWD}"
  local editor_pane ai_pane ai2_pane
  local ai="$1"
  local ai2="$2"

  editor_pane="$TMUX_PANE"
  tmux rename-window -t "$editor_pane" "$(basename "$current_dir")"

  tmux split-window -v -p 15 -t "$editor_pane" -c "$current_dir"
  ai_pane=$(tmux split-window -h -p 30 -t "$editor_pane" -c "$current_dir" -P -F '#{pane_id}')

  if [[ -n $ai2 ]]; then
    ai2_pane=$(tmux split-window -v -t "$ai_pane" -c "$current_dir" -P -F '#{pane_id}')
    tmux send-keys -t "$ai2_pane" "$ai2" C-m
  fi

  tmux send-keys -t "$ai_pane" "$ai" C-m
  tmux send-keys -t "$editor_pane" "$EDITOR ." C-m
}

# Tmux Dev Square: editor, diff watch, terminal, opencode
tds() {
  [[ -n $1 ]] && { echo "Usage: tds"; return 1; }
  [[ -z $TMUX ]] && { echo "You must start tmux to use tds."; return 1; }

  local current_dir="${PWD}"
  local editor_pane diff_pane terminal_pane opencode_pane

  editor_pane="$TMUX_PANE"
  tmux rename-window -t "$editor_pane" "$(basename "$current_dir")"

  terminal_pane=$(tmux split-window -v -p 50 -t "$editor_pane" -c "$current_dir" -P -F '#{pane_id}')
  diff_pane=$(tmux split-window -h -p 50 -t "$editor_pane" -c "$current_dir" -P -F '#{pane_id}')
  opencode_pane=$(tmux split-window -h -p 50 -t "$terminal_pane" -c "$current_dir" -P -F '#{pane_id}')

  tmux send-keys -t "$editor_pane" -l "nvim ."
  tmux send-keys -t "$editor_pane" C-m
  tmux send-keys -t "$diff_pane" -l "hunk diff --watch"
  tmux send-keys -t "$diff_pane" C-m
  tmux send-keys -t "$opencode_pane" -l "opencode"
  tmux send-keys -t "$opencode_pane" C-m

  tmux select-pane -t "$editor_pane"
}

# Multiple tdl windows, one per subdirectory
tdlm() {
  [[ -z $1 ]] && { echo "Usage: tdlm <c|cx|codex|other_ai> [<second_ai>]"; return 1; }
  [[ -z $TMUX ]] && { echo "You must start tmux to use tdlm."; return 1; }

  local ai="$1"
  local ai2="$2"
  local base_dir="$PWD"
  local first=true

  tmux rename-session "$(basename "$base_dir" | tr '.:' '--')"

  for dir in "$base_dir"/*/; do
    [[ -d $dir ]] || continue
    local dirpath="${dir%/}"

    if $first; then
      tmux send-keys -t "$TMUX_PANE" "cd '$dirpath' && tdl $ai $ai2" C-m
      first=false
    else
      local pane_id=$(tmux new-window -c "$dirpath" -P -F '#{pane_id}')
      tmux send-keys -t "$pane_id" "tdl $ai $ai2" C-m
    fi
  done
}

# Multi-pane swarm in tmux
tsl() {
  [[ -z $1 || -z $2 ]] && { echo "Usage: tsl <pane_count> <command>"; return 1; }
  [[ -z $TMUX ]] && { echo "You must start tmux to use tsl."; return 1; }

  local count="$1"
  local cmd="$2"
  local current_dir="${PWD}"
  local -a panes

  tmux rename-window -t "$TMUX_PANE" "$(basename "$current_dir")"

  panes+=("$TMUX_PANE")

  while (( ${#panes[@]} < count )); do
    local new_pane
    local split_target="${panes[-1]}"
    new_pane=$(tmux split-window -h -t "$split_target" -c "$current_dir" -P -F '#{pane_id}')
    panes+=("$new_pane")
    tmux select-layout -t "${panes[0]}" tiled
  done

  for pane in "${panes[@]}"; do
    tmux send-keys -t "$pane" "$cmd" C-m
  done

  tmux select-pane -t "${panes[0]}"
}

# Create a worktree + branch from the current git directory
ga() {
  if [[ -z "$1" ]]; then
    echo "Usage: ga [branch name]"
    return 1
  fi

  local branch="$1"
  local base="$(basename "$PWD")"
  local wt_path="../${base}--${branch}"

  git worktree add -b "$branch" "$wt_path"
  mise trust "$wt_path"
  cd "$wt_path"
}

# Remove worktree + branch from within the active worktree
gd() {
  if gum confirm "Remove worktree and branch?"; then
    local cwd base branch root worktree

    cwd="$(pwd)"
    worktree="$(basename "$cwd")"

    root="${worktree%%--*}"
    branch="${worktree#*--}"

    if [[ "$root" != "$worktree" ]]; then
      cd "../$root"
      git worktree remove "$cwd" --force || return 1
      git branch -D "$branch"
    fi
  fi
}
EOF

  # --- platform-specific: drives + rsync watchers ---
  if [[ $IS_MAC -eq 1 ]]; then
    cat <<'EOF' >> "$BASH_DIR/functions.sh"
# Write iso file to a disk (macOS — uses diskutil)
iso2sd() {
  if (( $# < 1 )); then
    echo "Usage: iso2sd <input_file> [output_device]"
    echo "Example: iso2sd ~/Downloads/ubuntu.iso /dev/disk2"
    return 1
  fi

  local iso="$1"
  local drive="$2"

  if [[ -z $drive ]]; then
    echo "External disks:"
    diskutil list external
    read -rp "Device (e.g. /dev/disk2): " drive
  fi

  local raw="$drive"
  [[ $drive != *rdisk* ]] && raw="${drive/disk/rdisk}"

  diskutil unmountDisk "$drive"
  sudo dd bs=4m if="$iso" of="$raw"
  diskutil eject "$drive"
}

# Format a disk as exFAT (macOS)
format-drive() {
  if (( $# != 2 )); then
    echo "Usage: format-drive <device> <name>"
    echo "Example: format-drive /dev/disk2 'My Stuff'"
    echo -e "\nAvailable disks:"
    diskutil list
    return 1
  fi

  echo "WARNING: This will completely erase all data on $1 and label it '$2'."
  read -rp "Are you sure you want to continue? (y/N): " confirm

  if [[ $confirm =~ ^[Yy]$ ]]; then
    sudo diskutil eraseDisk exFAT "$2" "$1"
    echo "Drive $1 formatted as exFAT and labeled '$2'."
  fi
}

# Rsync-on-change watchers (macOS — uses fswatch)
rsw() {
  (( $# != 2 )) && { echo "Usage: rsw <source> <destination>"; return 1; }
  local src="${1%/}" dest="$2"
  command -v fswatch &>/dev/null || { echo "Install fswatch first: brew install fswatch"; return 1; }

  rsync -a "$src/" "$dest"
  ( while true; do fswatch -1 -r "$src"; rsync -a "$src/" "$dest"; done ) >/dev/null 2>&1 &
  echo "Watching $src -> $dest"
}

lsw() { pgrep -af fswatch || echo "No active watches"; }
dsw() { pkill -f fswatch && echo "Stopped watches" || echo "No active watches"; }
EOF
  else
    cat <<'EOF' >> "$BASH_DIR/functions.sh"
# Write iso file to sd card (Linux)
iso2sd() {
  if (( $# < 1 )); then
    echo "Usage: iso2sd <input_file> [output_device]"
    echo "Example: iso2sd ~/Downloads/ubuntu-25.04-desktop-amd64.iso /dev/sda"
    return 1
  fi

  local iso="$1"
  local drive="$2"

  if [[ -z $drive ]]; then
    local available_sds=$(lsblk -dpno NAME | grep -E '/dev/sd')

    if [[ -z $available_sds ]]; then
      echo "No SD drives found and no drive specified"
      return 1
    fi

    drive=$(omarchy-drive-select "$available_sds")

    if [[ -z $drive ]]; then
      echo "No drive selected"
      return 1
    fi
  fi

  sudo dd bs=4M status=progress oflag=sync if="$iso" of="$drive"
  sudo eject "$drive"
}

# Format an entire drive for a single partition using exFAT (Linux)
format-drive() {
  if (( $# != 2 )); then
    echo "Usage: format-drive <device> <name>"
    echo "Example: format-drive /dev/sda 'My Stuff'"
    echo -e "\nAvailable drives:"
    lsblk -d -o NAME -n | awk '{print "/dev/"$1}'
  else
    echo "WARNING: This will completely erase all data on $1 and label it '$2'."
    read -rp "Are you sure you want to continue? (y/N): " confirm

    if [[ $confirm =~ ^[Yy]$ ]]; then
      sudo wipefs -a "$1"
      sudo dd if=/dev/zero of="$1" bs=1M count=100 status=progress
      sudo parted -s "$1" mklabel gpt
      sudo parted -s "$1" mkpart primary 1MiB 100%
      sudo parted -s "$1" set 1 msftdata on

      partition="$([[ $1 == *"nvme"* ]] && echo "${1}p1" || echo "${1}1")"
      sudo partprobe "$1" || true
      sudo udevadm settle || true

      sudo mkfs.exfat -n "$2" "$partition"

      echo "Drive $1 formatted as exFAT and labeled '$2'."
    fi
  fi
}

# Rsync-on-change watchers (Linux — uses inotifywait): rsw starts one, lsw lists, dsw stops
rsw() {
  (( $# != 2 )) && echo "Usage: rsw <source> <destination>" && return 1
  local src="${1%/}" dest="$2"
  local sockets="${XDG_RUNTIME_DIR:-$HOME/.ssh/sockets}"
  mkdir -p "$sockets"
  local rsh="ssh -o ControlMaster=auto -o ControlPath=$sockets/rsw-%r@%h:%p -o ControlPersist=yes"
  setsid --fork env RSYNC_RSH="$rsh" bash -c 'rsync -a "$1/" "$2"; while inotifywait -r -q -e modify,create,delete,move "$1"; do rsync -a "$1/" "$2"; done' rsw-watch "$src" "$dest" >/dev/null 2>&1
  echo "Watching $src -> $dest"
}

lsw() {
  local pid cmd rest found=0
  while read -r pid cmd; do
    rest="${cmd##*rsw-watch }"
    echo "$pid: ${rest% *} -> ${rest##* }"
    found=1
  done < <(pgrep -af 'rsw-watch ')
  (( found )) || echo "No active watches"
}

dsw() {
  local pid found=0
  for pid in $(pgrep -f 'rsw-watch '); do
    kill -- -"$pid" 2>/dev/null && echo "Stopped watch (pid $pid)" && found=1
  done
  (( found )) || echo "No active watches"
}
EOF
  fi
  ok "functions.sh"
}

# ---------------------------------------------------------------------------
# 5. environment variables, shell options, init
# ---------------------------------------------------------------------------
write_envs() {
  step "Writing env / shell / init config"
  ensure_dir "$BASH_DIR"

  cat <<'EOF' > "$BASH_DIR/envs.sh"
# Valid UTF-8 locale. macOS ships no C.UTF-8 on older releases and Terminal
# apps can leave LC_* empty, which makes bash 5 warn "cannot change locale".
if [[ "$(uname -s)" == "Darwin" ]]; then
  export LANG="${LANG:-en_US.UTF-8}"
  export LC_ALL="${LC_ALL:-en_US.UTF-8}"
elif [[ -z "${LANG:-}" ]]; then
  export LANG="C.UTF-8"
fi

# Editor used by CLI
if command -v omarchy-launch-editor &>/dev/null; then
  export EDITOR="${EDITOR:-omarchy-launch-editor --inline}"
elif [[ -z "${EDITOR:-}" ]]; then
  if   command -v nvim &>/dev/null; then export EDITOR="nvim"
  elif command -v vim  &>/dev/null; then export EDITOR="vim"
  elif command -v nano &>/dev/null; then export EDITOR="nano"
  else export EDITOR="vi"; fi
fi
export SUDO_EDITOR="$EDITOR"

# Browser used by terminal programs to open URLs detached from the terminal
if command -v omarchy-launch-browser &>/dev/null; then
  export BROWSER="${BROWSER:-omarchy-launch-browser}"
fi

# Color everything through bat where possible
export BAT_THEME=ansi

# Color man pages with bat
export MANROFFOPT="-c"
export MANPAGER="sh -c 'col -bx | bat -l man -p'"

# User tool paths (mise shims, go install, pipx --user, ...)
for _d in "$HOME/.local/bin" "$HOME/go/bin"; do
  case ":$PATH:" in
    *":$_d:"*) ;;
    *) export PATH="$PATH:$_d" ;;
  esac
done
unset _d
EOF

  cat <<'EOF' > "$BASH_DIR/shell.sh"
# History control
shopt -s histappend
HISTCONTROL=ignoreboth
HISTSIZE=32768
HISTFILESIZE="${HISTSIZE}"

# Autocompletion (Linux + Homebrew paths)
if [[ -z "${BASH_COMPLETION_VERSINFO:-}" ]]; then
  _bc=""
  for _p in \
    /usr/share/bash-completion/bash_completion \
    /opt/homebrew/etc/bash_completion \
    /usr/local/etc/bash_completion \
    /etc/bash_completion; do
    [[ -f $_p ]] && { _bc=$_p; break; }
  done
  [[ -n $_bc ]] && source "$_bc"
  unset _bc _p
fi

# Ensure command hashing is off for mise
set +h
EOF

  cat <<'EOF' > "$BASH_DIR/init.sh"
# mise (task/tool version manager)
if command -v mise &> /dev/null; then
  eval "$(mise activate bash)"
fi

# starship prompt
if [[ $- == *i* ]] && [[ ${TERM:-} != "dumb" ]] && command -v starship &> /dev/null; then
  eval "$(starship init bash --print-full-init)"
fi

# zoxide smart cd
if command -v zoxide &> /dev/null; then
  eval "$(zoxide init bash)"
fi

# try (sandboxed commands)
if command -v try &> /dev/null; then
  try() {
    unset -f try
    eval "$(SHELL=/bin/bash command try init ~/Work/tries)"
    try "$@"
  }
fi

# fzf key bindings (Ctrl-R, Ctrl-T, Alt-C) — Linux + Homebrew paths
if command -v fzf &> /dev/null; then
  if [[ -f /usr/share/fzf/key-bindings.bash ]]; then
    source /usr/share/fzf/key-bindings.bash
  elif command -v brew &> /dev/null; then
    source "$(brew --prefix)/opt/fzf/shell/key-bindings.bash" 2>/dev/null
  fi
fi
EOF
  ok "envs.sh shell.sh init.sh"
}

write_inputrc() {
  step "Writing readline config (~/.inputrc)"
  backup "$HOME/.inputrc"
  cat <<'EOF' > "$HOME/.inputrc"
set meta-flag on
set input-meta on
set output-meta on
set convert-meta off
set completion-ignore-case on
set completion-prefix-display-length 2
set show-all-if-ambiguous on
set show-all-if-unmodified on

# Arrow keys match what you've typed so far against your command history
"\e[A": history-search-backward
"\e[B": history-search-forward
"\e[C": forward-char
"\e[D": backward-char

# Immediately add a trailing slash when autocompleting symlinks to directories
set mark-symlinked-directories on

# Do not autocomplete hidden files unless the pattern explicitly begins with a dot
set match-hidden-files off

# Show all autocomplete results at once
set page-completions off

# If there are more than 200 possible completions for a word, ask to show them all
set completion-query-items 200

# Show extra file information when completing, like `ls -F` does
set visible-stats on

# Be more intelligent when autocompleting by also looking at the text after
# the cursor.
set skip-completed-text on

# Coloring for Bash 4 tab completions.
set colored-stats on

# Cycle forward and backward through completion candidates (tab/shift+tab)
TAB: menu-complete
"\e[Z": menu-complete-backward

# On first Tab, complete the common prefix before cycling candidates
set menu-complete-display-prefix on
EOF
  ok ".inputrc"
}

# ---------------------------------------------------------------------------
# 6. wire everything into ~/.bashrc
# ---------------------------------------------------------------------------
write_bashrc() {
  step "Wiring config into ~/.bashrc"
  local marker_start="# >>> omarchy shell setup (setup-shell.sh) >>>"
  local marker_end="# <<< omarchy shell setup <<<"

  [[ -f "$HOME/.bashrc" ]] || touch "$HOME/.bashrc"

  if grep -q "$marker_start" "$HOME/.bashrc"; then
    local tmp; tmp=$(mktemp)
    awk -v s="$marker_start" -v e="$marker_end" '
      $0 == s { skip=1; next }
      $0 == e { skip=0; next }
      !skip { print }
    ' "$HOME/.bashrc" > "$tmp"
    cat "$tmp" > "$HOME/.bashrc"
    rm -f "$tmp"
  fi

  cat >> "$HOME/.bashrc" <<'EOF'

# >>> omarchy shell setup (setup-shell.sh) >>>
if [[ $- == *i* ]]; then
  for _f in envs.sh shell.sh aliases.sh functions.sh init.sh; do
    [[ -f "$HOME/.config/bash/$_f" ]] && source "$HOME/.config/bash/$_f"
  done
  unset _f
  bind -f "$HOME/.config/bash/inputrc"
fi
# <<< omarchy shell setup <<<
EOF
  ok "~/.bashrc"
}

# ---------------------------------------------------------------------------
# 6b. make login shells source ~/.bashrc (macOS Terminal.app opens login shells)
# ---------------------------------------------------------------------------
write_profile() {
  step "Ensuring login shell reads ~/.bashrc"
  local f="$HOME/.bash_profile"
  [[ -f $f ]] || touch "$f"
  if grep -q '\.bashrc' "$f"; then
    ok "~/.bash_profile already sources ~/.bashrc"
  else
    printf '\n# Source ~/.bashrc for interactive login shells (added by setup-shell.sh)\n[[ -f ~/.bashrc ]] && . ~/.bashrc\n' >> "$f"
    ok "~/.bash_profile now sources ~/.bashrc"
  fi
}

# ---------------------------------------------------------------------------
# 7. terminal emulator colors
# ---------------------------------------------------------------------------
write_terminal_colors() {
  step "Writing terminal emulator themes"
  local T
  for T in alacritty foot ghostty kitty; do
    # foot is Linux/Wayland-only.
    [[ $T == "foot" && $IS_MAC -eq 1 ]] && continue
    case "$T" in
      alacritty)
        ensure_dir "$CONFIG_DIR/alacritty"
        backup "$CONFIG_DIR/alacritty/alacritty.toml"
        cat <<'EOF' > "$CONFIG_DIR/alacritty/alacritty.toml"
[env]
TERM = "xterm-256color"

[terminal]
osc52 = "CopyPaste"

[font]
normal = { family = "JetBrainsMono Nerd Font", style = "Regular" }
bold = { family = "JetBrainsMono Nerd Font", style = "Bold" }
italic = { family = "JetBrainsMono Nerd Font", style = "Italic" }
size = 11

[window]
padding.x = 14
padding.y = 14
decorations = "None"

[colors.primary]
background = "#121212"
foreground = "#bebebe"

[colors.cursor]
text = "#121212"
cursor = "#bebebe"

[colors.vi_mode_cursor]
text = "#121212"
cursor = "#bebebe"

[colors.search.matches]
foreground = "#121212"
background = "#b91c1c"

[colors.search.focused_match]
foreground = "#121212"
background = "#D35F5F"

[colors.footer_bar]
foreground = "#121212"
background = "#bebebe"

[colors.selection]
text = "#bebebe"
background = "#2a2a2a"

[colors.normal]
black = "#121212"
red = "#D35F5F"
green = "#FFC107"
yellow = "#b91c1c"
blue = "#e68e0d"
magenta = "#D35F5F"
cyan = "#bebebe"
white = "#bebebe"

[colors.bright]
black = "#333333"
red = "#B91C1C"
green = "#FFC107"
yellow = "#b90a0a"
blue = "#f59e0b"
magenta = "#B91C1C"
cyan = "#eaeaea"
white = "#bebebe"

[keyboard]
bindings = [
{ key = "Insert", mods = "Shift", action = "Paste" },
{ key = "Insert", mods = "Control", action = "Copy" },
{ key = "Return", mods = "Shift", chars = "\u001B[13;2u" },
{ key = "Return", mods = "Alt|Shift", chars = "\u001B[13;4u" }
]
EOF
        ;;
      foot)
        ensure_dir "$CONFIG_DIR/foot"
        backup "$CONFIG_DIR/foot/foot.ini"
        cat <<'EOF' > "$CONFIG_DIR/foot/foot.ini"
[main]
term=xterm-256color
font=JetBrainsMono Nerd Font:size=11
pad=14x14
initial-window-mode=windowed
workers=0

[scrollback]
lines=10000
multiplier=7.0

[cursor]
style=block
blink=no

[colors-dark]
foreground=bebebe
background=121212
blur=yes
selection-foreground=bebebe
selection-background=2a2a2a

cursor=121212 bebebe

regular0=121212
regular1=D35F5F
regular2=FFC107
regular3=b91c1c
regular4=e68e0d
regular5=D35F5F
regular6=bebebe
regular7=bebebe

bright0=333333
bright1=B91C1C
bright2=FFC107
bright3=b90a0a
bright4=f59e0b
bright5=B91C1C
bright6=eaeaea
bright7=bebebe

[key-bindings]
clipboard-copy=Control+Insert Control+Shift+c XF86Copy
primary-paste=none
clipboard-paste=Shift+Insert Control+Shift+v XF86Paste

[text-bindings]
\x1b[13;2u=Shift+Return
\x1b[13;4u=Mod1+Shift+Return
EOF
        ;;
      ghostty)
        ensure_dir "$CONFIG_DIR/ghostty"
        backup "$CONFIG_DIR/ghostty/config"
        cat <<'EOF' > "$CONFIG_DIR/ghostty/config"
# Colors
background = #121212
foreground = #bebebe
cursor-color = #bebebe
selection-background = #2a2a2a
selection-foreground = #bebebe

palette = 0=#121212
palette = 1=#D35F5F
palette = 2=#FFC107
palette = 3=#b91c1c
palette = 4=#e68e0d
palette = 5=#D35F5F
palette = 6=#bebebe
palette = 7=#bebebe
palette = 8=#333333
palette = 9=#B91C1C
palette = 10=#FFC107
palette = 11=#b90a0a
palette = 12=#f59e0b
palette = 13=#B91C1C
palette = 14=#eaeaea
palette = 15=#bebebe

# Font
font-family = "JetBrainsMono Nerd Font"
font-style = Regular
font-size = 11

# Window
window-theme = ghostty
window-padding-x = 14
window-padding-y = 14
confirm-close-surface=false
resize-overlay = never
gtk-toolbar-style = flat

# Cursor
cursor-style = "block"
cursor-style-blink = false

shell-integration-features = no-cursor,ssh-env

# Keyboard
keybind = shift+insert=paste_from_clipboard
keybind = control+insert=copy_to_clipboard
keybind = shift+enter=csi:13;2u
keybind = alt+shift+enter=csi:13;4u
keybind = super+control+shift+alt+arrow_down=resize_split:down,100
keybind = super+control+shift+alt+arrow_up=resize_split:up,100
keybind = super+control+shift+alt+arrow_left=resize_split:left,100
keybind = super+control+shift+alt+arrow_right=resize_split:right,100

mouse-scroll-multiplier = 0.95
async-backend = epoll
EOF
        ;;
      kitty)
        ensure_dir "$CONFIG_DIR/kitty"
        backup "$CONFIG_DIR/kitty/kitty.conf"
        cat <<'EOF' > "$CONFIG_DIR/kitty/kitty.conf"
foreground #bebebe
background #121212
selection_foreground #bebebe
selection_background #2a2a2a

cursor #bebebe
cursor_text_color #121212

dynamic_background_opacity yes

active_border_color #e68e0d
active_tab_background #e68e0d

color0 #121212
color1 #D35F5F
color2 #FFC107
color3 #b91c1c
color4 #e68e0d
color5 #D35F5F
color6 #bebebe
color7 #bebebe
color8 #333333
color9 #B91C1C
color10 #FFC107
color11 #b90a0a
color12 #f59e0b
color13 #B91C1C
color14 #eaeaea
color15 #bebebe

font_size 11.0
EOF
        ;;
    esac
  done
  ok "terminal themes written"
}

# ---------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------
main() {
  printf '%s\n' "${C_TITLE}Omarchy shell setup — Arch / Debian / Ubuntu / macOS${C_OFF}"

  install_deps
  check_shell
  write_starship
  write_aliases
  write_functions
  write_envs
  write_inputrc
  write_bashrc
  write_profile
  write_terminal_colors

  echo
  printf '%sDone.%s\n' "$C_OK" "$C_OFF"
  note "Start a new shell (or run 'exec bash') to pick up the changes."
  note "Terminal emulators: restart (or open a new window) to see the new colors."
  note "Reminder: install 'JetBrainsMono Nerd Font' if the icons look broken."
  if [[ $IS_MAC -eq 1 ]]; then
    note "macOS: 'foot' was skipped (Linux/Wayland only); use alacritty, ghostty or kitty."
    note "macOS: select 'JetBrainsMono Nerd Font' in your terminal (iTerm2/Terminal.app) for the icons."
    note "macOS: if a terminal still opens zsh/old bash, check its 'Shells open with' setting"
    note "       (iTerm2: Profiles > General > Command; Terminal.app: Settings > General)."
  fi
}

main "$@"
