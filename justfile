# Dotfiles setup for macOS
# Run `just` or `just --list` to see available commands

set shell := ["bash", "-uc"]
set quiet

# Repository root
root := justfile_directory()

# Show available commands
[group('setup')]
default:
    @just --list --unsorted

# Full setup: brew, sync, fish, plugins, config
[group('setup')]
all: brew-all sync fish plugins config

# Symlink all configs to standard locations
[group('setup')]
sync: _sync-dirs _sync-fish _sync-editors _sync-terminal _sync-git _sync-security _sync-ai _sync-sesh _sync-lumen _sync-misc _sync-swiftbar _sync-local _sync-launchd _sync-permissions

# Install main Brewfile packages
[group('brew')]
brew:
    brew bundle --verbose

# Install personal Brewfile packages
[group('brew')]
brew-personal:
    brew bundle --file=Brewfile.personal --verbose

# Install both Brewfiles
[group('brew')]
brew-all: brew brew-personal

# Setup Fish shell as default
[group('shell')]
fish:
    fish -c "curl -sL https://raw.githubusercontent.com/jorgebucaran/fisher/main/functions/fisher.fish | source && fisher update"
    @grep -q /opt/homebrew/bin/fish /etc/shells || (echo "Adding fish to /etc/shells (requires sudo)..." && echo /opt/homebrew/bin/fish | sudo tee -a /etc/shells)
    @[ "$SHELL" = "/opt/homebrew/bin/fish" ] && echo "Fish is already the default shell" || chsh -s /opt/homebrew/bin/fish

# Install all plugins (vim, tmux, docker, npm, yazi)
[group('plugins')]
plugins: _vim-plugins _tmux-plugins _docker-completions _npm-global _yazi-flavors

# Apply macOS system preferences
[group('system')]
config:
    {{ root }}/macos

# Install root-owned copies of the tailscaled/ctrld daemons from Homebrew and restart them (sudo)
[group('system')]
daemons:
    #!/usr/bin/env bash
    set -euo pipefail
    [ "$(id -u)" -eq 0 ] || { echo "Run with sudo: sudo just daemons"; exit 1; }
    # Root daemons must not run binaries the user can modify (/opt/homebrew is user-owned),
    # so each one runs a root-owned copy in /usr/local/bin.
    stale() { # $1=Homebrew binary $2=root-owned copy
        [ -x "$1" ] || { echo "Missing $1; brew install it first"; exit 1; }
        [ -L "$2" ] || ! cmp -s "$1" "$2"
    }
    deploy() { # $1=Homebrew binary $2=root-owned copy
        install -d -o root -g wheel -m 755 "$(dirname "$2")"
        install -o root -g wheel -m 755 "$1" "$2.new"
        mv -f "$2.new" "$2"
        echo "Deployed $2"
    }
    loaded() { launchctl print "system/$1" >/dev/null 2>&1; }
    running() { launchctl print "system/$1" 2>/dev/null | grep -q 'state = running'; }
    start() { # $1=label $2=plist: restart the daemon, loading it when unloaded
        if loaded "$1"; then launchctl kickstart -k "system/$1"; else launchctl bootstrap system "$2"; fi
    }
    reload() { # $1=label $2=plist: re-read the plist and start the daemon
        launchctl bootout "system/$1" 2>/dev/null || true
        for _ in $(seq 20); do loaded "$1" || break; sleep 0.5; done
        launchctl bootstrap system "$2"
    }
    pb=/usr/libexec/PlistBuddy
    set_key() { # $1=plist $2=key $3=type $4=value; sets edited=true when it changes the plist
        local cur
        cur=$($pb -c "Print :$2" "$1" 2>/dev/null || true)
        [ "$cur" != "$4" ] || return 0
        # Set keeps the key in place; a missing key or one of another type (a KeepAlive dict) is re-added
        if [ -z "$cur" ] || ! $pb -c "Set :$2 $4" "$1" 2>/dev/null; then
            $pb -c "Delete :$2" "$1" 2>/dev/null || true
            $pb -c "Add :$2 $3 $4" "$1"
        fi
        # PlistBuddy exits 0 even when it cannot save, so read the value back
        [ "$($pb -c "Print :$2" "$1" 2>/dev/null || true)" = "$4" ] || { echo "Could not set $2 in $1"; exit 1; }
        edited=true
    }

    label=com.tailscale.tailscaled
    plist=/Library/LaunchDaemons/$label.plist
    if [ -f "$plist" ]; then
        changed=false; edited=false
        if stale /opt/homebrew/opt/tailscale/bin/tailscaled /usr/local/bin/tailscaled; then
            deploy /opt/homebrew/opt/tailscale/bin/tailscaled /usr/local/bin/tailscaled
            changed=true
        fi
        # Run the copy, and restart it if it exits (Tailscale's installer sets RunAtLoad only)
        # (set_key runs outside any condition, so a failed write aborts under set -e)
        if $pb -c 'Print :Program' "$plist" >/dev/null 2>&1; then
            set_key "$plist" Program string /usr/local/bin/tailscaled
        else
            set_key "$plist" ProgramArguments:0 string /usr/local/bin/tailscaled
        fi
        set_key "$plist" KeepAlive bool true
        if $edited; then reload "$label" "$plist"
        elif $changed || ! running "$label"; then start "$label" "$plist"; fi
    fi

    label=ctrld
    plist=/Library/LaunchDaemons/$label.plist
    if [ -f "$plist" ]; then
        changed=false
        if stale /opt/homebrew/opt/ctrld/bin/ctrld /usr/local/bin/ctrld; then
            deploy /opt/homebrew/opt/ctrld/bin/ctrld /usr/local/bin/ctrld
            changed=true
        fi
        # `ctrld start` with flags re-registers the service with the binary that runs it
        if [ "$($pb -c 'Print :ProgramArguments:0' "$plist" 2>/dev/null || true)" != /usr/local/bin/ctrld ]; then
            /usr/local/bin/ctrld start --config /etc/controld/ctrld.toml --intercept-mode off
        elif $changed || ! running "$label"; then start "$label" "$plist"; fi
    fi

    sleep 2
    failed=0
    for label in com.tailscale.tailscaled ctrld; do
        [ -f "/Library/LaunchDaemons/$label.plist" ] || continue
        if running "$label"; then echo "$label: running"; else echo "$label: NOT running"; failed=1; fi
    done
    exit "$failed"

# Spoof tailnet names in a Control D profile, so devices resolving through Control D reach them ("-n" = dry run)
[group('system')]
controld-tailnet $profile="Aggressive" $dry="":
    #!/usr/bin/env bash
    set -euo pipefail
    export LC_ALL=C
    case "$profile" in -n|--dry-run) dry=$profile; profile=Aggressive ;; esac
    case "$dry" in ""|-n|--dry-run) ;; *) echo "Usage: just controld-tailnet [profile] [-n]"; exit 2 ;; esac
    folder=Tailscale comment="tailnet (just controld-tailnet)"
    api=(cdctl -p "$profile" -q -y)
    n=(); [ -z "$dry" ] || n=(--dry-run)
    status=$(tailscale status --json)
    # A stopped or starting node lists no peers, and syncing then would delete their rules
    [ "$(jq -r '.BackendState // ""' <<<"$status")" = Running ] || { echo "Tailscale is not running; nothing synced"; exit 1; }
    # hostname <tab> IPv4 <tab> IPv6 for every node under this tailnet's MagicDNS suffix
    want=$(jq -r '(.MagicDNSSuffix // "") as $s | select($s != "") | ([.Self] + [.Peer // {} | .[]])[]
        | [(.DNSName // "" | rtrimstr(".")), ((.TailscaleIPs // []) | map(select(test("^100\\."))) | .[0] // ""),
           ((.TailscaleIPs // []) | map(select(contains(":"))) | .[0] // "")]
        | select((.[0] | endswith("." + $s) and test("^[a-z0-9][a-z0-9.-]*$")) and .[1] != "") | @tsv' <<<"$status" | sort -u)
    [ -n "$want" ] || { echo "No tailnet names found; nothing synced"; exit 1; }
    # Reads fail loudly: treating a failed read as "no rules" would recreate or delete rules
    folders=$(cdctl -p "$profile" -q folder list --json)
    rules=$(cdctl -p "$profile" -q rule list --json)
    in_folder=(--folder "$folder")
    if ! jq -e --arg f "$folder" 'any(.[]; .name == $f)' <<<"$folders" >/dev/null; then
        "${api[@]}" folder create "$folder" ${n[@]+"${n[@]}"}
        [ -z "$dry" ] || in_folder=() # a dry run creates no folder to put rules in
    fi
    # hostname <tab> IPv4 <tab> IPv6 <tab> action <tab> enabled <tab> folder, for every rule in the profile
    have=$(jq -r '.[] | [.hostname, (.via // ""), (.via6 // ""), (.action // ""), (.enabled | tostring), (.folder // "")] | @tsv' <<<"$rules")
    while IFS=$'\t' read -r host v4 v6; do
        cur=$(awk -F'\t' -v h="$host" '$1 == h' <<<"$have")
        [ "$cur" != "$(printf '%s\t%s\t%s\tspoof\ttrue\t%s' "$host" "$v4" "$v6" "$folder")" ] || continue
        args=(--action spoof --via "$v4" --enabled)
        [ -z "$v6" ] || args+=(--via6 "$v6")
        # `rule update` merges, so it cannot clear an IPv6 target: recreate the rule instead
        if [ -n "$cur" ] && { [ -n "$v6" ] || [ -z "$(cut -f3 <<<"$cur")" ]; }; then
            echo "update $host"; "${api[@]}" rule update "$host" "${args[@]}" ${in_folder[@]+"${in_folder[@]}"} ${n[@]+"${n[@]}"}
            continue
        fi
        if [ -n "$cur" ]; then echo "delete $host"; "${api[@]}" rule delete "$host" ${n[@]+"${n[@]}"}; fi
        echo "create $host"; "${api[@]}" rule create "$host" "${args[@]}" ${in_folder[@]+"${in_folder[@]}"} --comment "$comment" ${n[@]+"${n[@]}"}
    done <<<"$want"
    # Drop the folder's rules for nodes that left the tailnet
    stale=$(awk -F'\t' -v f="$folder" '$6 == f { print $1 }' <<<"$have" | sort -u | comm -23 - <(cut -f1 <<<"$want" | sort -u))
    while IFS= read -r host; do
        [ -n "$host" ] || continue
        echo "delete $host"; "${api[@]}" rule delete "$host" ${n[@]+"${n[@]}"}
    done <<<"$stale"
    echo "$profile: $(wc -l <<<"$want" | tr -d ' ') tailnet names in folder $folder"

# Remove all symlinked configs
[group('system')]
[confirm('This will remove all symlinked configs. Continue?')]
clean:
    -launchctl unload ~/Library/LaunchAgents/com.joaodrp.dark-notify.plist 2>/dev/null
    rm -f ~/Library/LaunchAgents/com.joaodrp.dark-notify.plist
    rm -f ~/.vimrc
    rm -f ~/.config/nvim/init.lua
    rm -f ~/.config/ghostty/config
    rm -f ~/.config/fish/config.fish
    rm -f ~/.config/fish/fish_plugins
    rm -f ~/.config/fish/functions/fish_user_key_bindings.fish
    rm -f ~/.config/fish/functions/fzf_key_bindings.fish
    rm -f ~/.config/fish/functions/hidden.fish
    rm -f ~/.config/fish/functions/sync_theme.fish
    rm -f ~/.config/fish/functions/_pure_set_gruvbox.fish
    rm -f ~/.config/fish/functions/upgrade.fish
    rm -f ~/.config/fish/functions/cdr.fish
    rm -f ~/.config/fish/functions/co.fish
    rm -f ~/.config/fish/functions/hb.fish
    rm -f ~/.config/fish/functions/prv.fish
    rm -f ~/.config/fish/functions/ghpr.fish
    rm -f ~/.config/fish/functions/afk.fish
    rm -f ~/.config/fish/functions/mc.fish
    rm -f ~/.config/fish/functions/pubkey.fish
    rm -f ~/.config/fish/functions/wifi_pass.fish
    rm -f ~/.config/fish/functions/ta.fish
    rm -f ~/.config/fish/functions/tdl.fish
    rm -f ~/.config/fish/functions/tdlm.fish
    rm -f ~/.config/fish/functions/tsl.fish
    rm -f ~/.config/fish/functions/vim.fish
    rm -f ~/.config/fish/fzf/gruvbox-dark-hard.fish
    rm -f ~/.config/fish/fzf/gruvbox-light-hard.fish
    rm -f ~/.config/fish/conf.d/_done.fish
    rm -f ~/.config/fish/conf.d/pure_theme.fish
    rm -f ~/.tmux.conf
    rm -f ~/.tmux/tmuxline-dark.conf
    rm -f ~/.tmux/tmuxline-light.conf
    rm -f ~/.gnupg/gpg.conf
    rm -f ~/.gnupg/gpg-agent.conf
    rm -f ~/.tigrc
    rm -f ~/.config/lazygit/config.yml
    rm -f ~/.gitconfig
    rm -f ~/.gitconfig-github
    rm -f ~/.gitignore
    rm -rf ~/.config/git/hooks
    rm -f ~/.ssh/config
    rm -f ~/.1password/agent.sock
    rm -f ~/.dockerignore
    rm -f ~/.ignore
    rm -f ~/.hushlogin
    rm -f ~/.psqlrc
    rm -f ~/.config/bat/config
    rm -f ~/.mitmproxy/config.yaml
    rm -f ~/AGENTS.md
    rm -f ~/.config/opencode/opencode.json
    rm -f ~/.config/opencode/AGENTS.md
    rm -f ~/.config/opencode/themes/gruvbox-dark-hard.json
    rm -f ~/.config/opencode/themes/gruvbox-light-hard.json
    rm -f ~/.claude/CLAUDE.md
    rm -f ~/.claude/settings.json
    rm -f ~/.claude/hooks/statusline.sh
    rm -f ~/.codex/config.toml
    rm -f ~/.codex/AGENTS.md
    rm -f ~/.cc-safety-net/config.json
    rm -f ~/Library/Application\ Support/Code/User/settings.json
    rm -f ~/Library/Application\ Support/Code/User/keybindings.json
    rm -f ~/.local/bin/cmux
    rm -f ~/.local/bin/ccc
    rm -f ~/.config/zed/settings.json
    rm -f ~/.config/zellij/config.kdl
    rm -f ~/.config/zellij/themes/gruvbox-dark-hard.kdl
    rm -f ~/.config/zellij/themes/gruvbox-light-hard.kdl
    rm -f ~/.config/zellij/layouts/default.kdl
    rm -f ~/.config/sesh/sesh.toml
    rm -f ~/.config/lumen/lumen.config.json
    rm -f ~/.config/yazi/yazi.toml
    rm -f ~/.config/yazi/theme.toml
    rm -f ~/.config/yazi/keymap.toml
    rm -f ~/.config/yazi/init.lua
    rm -f ~/.config/yazi/flavors/gruvbox-dark-hard.yazi
    rm -f ~/.config/yazi/flavors/gruvbox-light-hard.yazi
    -defaults delete com.ameba.SwiftBar PluginDirectory 2>/dev/null

# --- Private recipes (underscore prefix hides from --list) ---

_sync-dirs:
    mkdir -p ~/Developer/github.com
    mkdir -p ~/Developer/gitlab.com
    mkdir -p ~/.config/sesh
    mkdir -p ~/.config/lumen
    mkdir -p ~/.config/ghostty
    mkdir -p ~/.config/fish
    mkdir -p ~/.config/fish/functions.local
    mkdir -p ~/.config/fish/functions
    mkdir -p ~/.config/fish/fzf
    mkdir -p ~/.config/fish/conf.d
    mkdir -p ~/.tmux/
    mkdir -p ~/.gnupg/
    mkdir -p ~/.ssh
    mkdir -p ~/.ssh/sockets
    mkdir -p ~/.1password
    mkdir -p ~/.config/git
    mkdir -p ~/.config/lazygit
    mkdir -p ~/.local/bin
    mkdir -p ~/Developer
    mkdir -p ~/.mitmproxy/
    mkdir -p ~/.config/bat/
    mkdir -p ~/.config/opencode/
    mkdir -p ~/.config/opencode/themes
    mkdir -p ~/.claude
    mkdir -p ~/.claude/hooks
    mkdir -p ~/.codex
    mkdir -p ~/.cc-safety-net
    mkdir -p ~/Library/LaunchAgents
    mkdir -p ~/Library/Application\ Support/Code/User
    mkdir -p ~/.config/nvim
    mkdir -p ~/.config/zed
    mkdir -p ~/.config/zellij
    mkdir -p ~/.config/zellij/themes
    mkdir -p ~/.config/zellij/layouts
    mkdir -p ~/.config/yazi
    mkdir -p ~/.config/yazi/flavors

_sync-fish:
    [ -f ~/.config/fish/config.fish ] || ln -s {{ root }}/fish/config.fish ~/.config/fish/config.fish
    ln -sf {{ root }}/fish/fish_plugins ~/.config/fish/fish_plugins
    ln -sf {{ root }}/fish/functions/fish_user_key_bindings.fish ~/.config/fish/functions/fish_user_key_bindings.fish
    ln -sf {{ root }}/fish/functions/fzf_key_bindings.fish ~/.config/fish/functions/fzf_key_bindings.fish
    ln -sf {{ root }}/fish/functions/hidden.fish ~/.config/fish/functions/hidden.fish
    ln -sf {{ root }}/fish/functions/sync_theme.fish ~/.config/fish/functions/sync_theme.fish
    ln -sf {{ root }}/fish/functions/_pure_set_gruvbox.fish ~/.config/fish/functions/_pure_set_gruvbox.fish
    ln -sf {{ root }}/fish/functions/upgrade.fish ~/.config/fish/functions/upgrade.fish
    ln -sf {{ root }}/fish/functions/cdr.fish ~/.config/fish/functions/cdr.fish
    ln -sf {{ root }}/fish/functions/co.fish ~/.config/fish/functions/co.fish
    ln -sf {{ root }}/fish/functions/hb.fish ~/.config/fish/functions/hb.fish
    ln -sf {{ root }}/fish/functions/prv.fish ~/.config/fish/functions/prv.fish
    ln -sf {{ root }}/fish/functions/ghpr.fish ~/.config/fish/functions/ghpr.fish
    ln -sf {{ root }}/fish/functions/afk.fish ~/.config/fish/functions/afk.fish
    ln -sf {{ root }}/fish/functions/mc.fish ~/.config/fish/functions/mc.fish
    ln -sf {{ root }}/fish/functions/pubkey.fish ~/.config/fish/functions/pubkey.fish
    ln -sf {{ root }}/fish/functions/wifi_pass.fish ~/.config/fish/functions/wifi_pass.fish
    ln -sf {{ root }}/fish/functions/ta.fish ~/.config/fish/functions/ta.fish
    ln -sf {{ root }}/fish/functions/tdl.fish ~/.config/fish/functions/tdl.fish
    ln -sf {{ root }}/fish/functions/tdlm.fish ~/.config/fish/functions/tdlm.fish
    ln -sf {{ root }}/fish/functions/tsl.fish ~/.config/fish/functions/tsl.fish
    ln -sf {{ root }}/fish/functions/vim.fish ~/.config/fish/functions/vim.fish
    ln -sf {{ root }}/fish/fzf/gruvbox-dark-hard.fish ~/.config/fish/fzf/gruvbox-dark-hard.fish
    ln -sf {{ root }}/fish/fzf/gruvbox-light-hard.fish ~/.config/fish/fzf/gruvbox-light-hard.fish
    ln -sf {{ root }}/fish/conf.d/_done.fish ~/.config/fish/conf.d/_done.fish
    ln -sf {{ root }}/fish/conf.d/pure_theme.fish ~/.config/fish/conf.d/pure_theme.fish

_sync-editors:
    [ -f ~/.vimrc ] || ln -s {{ root }}/.vimrc ~/.vimrc
    [ -f ~/.config/nvim/init.lua ] || ln -s {{ root }}/nvim/init.lua ~/.config/nvim/init.lua
    [ -f ~/Library/Application\ Support/Code/User/settings.json ] || ln -s {{ root }}/vscode/settings.json ~/Library/Application\ Support/Code/User/settings.json
    [ -f ~/Library/Application\ Support/Code/User/keybindings.json ] || ln -s {{ root }}/vscode/keybindings.json ~/Library/Application\ Support/Code/User/keybindings.json
    [ -f ~/.config/zed/settings.json ] || ln -s {{ root }}/zed/settings.json ~/.config/zed/settings.json

_sync-terminal:
    [ -f ~/.config/ghostty/config ] || ln -s {{ root }}/ghostty/config ~/.config/ghostty/config
    [ -f ~/.tmux.conf ] || ln -s {{ root }}/tmux/.tmux.conf ~/.tmux.conf
    [ -f ~/.tmux/tmuxline-dark.conf ] || ln -s {{ root }}/tmux/tmuxline-dark.conf ~/.tmux/tmuxline-dark.conf
    [ -f ~/.tmux/tmuxline-light.conf ] || ln -s {{ root }}/tmux/tmuxline-light.conf ~/.tmux/tmuxline-light.conf
    [ -f ~/.config/zellij/config.kdl ] || ln -s {{ root }}/zellij/config.kdl ~/.config/zellij/config.kdl
    ln -sf {{ root }}/zellij/themes/gruvbox-dark-hard.kdl ~/.config/zellij/themes/gruvbox-dark-hard.kdl
    ln -sf {{ root }}/zellij/themes/gruvbox-light-hard.kdl ~/.config/zellij/themes/gruvbox-light-hard.kdl
    ln -sf {{ root }}/zellij/layouts/default.kdl ~/.config/zellij/layouts/default.kdl
    ln -sf {{ root }}/yazi/yazi.toml ~/.config/yazi/yazi.toml
    ln -sf {{ root }}/yazi/theme.toml ~/.config/yazi/theme.toml
    ln -sf {{ root }}/yazi/keymap.toml ~/.config/yazi/keymap.toml
    ln -sf {{ root }}/yazi/init.lua ~/.config/yazi/init.lua

_sync-git:
    [ -f ~/.gitconfig ] || ln -s {{ root }}/.gitconfig ~/.gitconfig
    [ -f ~/.gitconfig-github ] || ln -s {{ root }}/.gitconfig-github ~/.gitconfig-github
    [ -f ~/.gitignore ] || ln -s {{ root }}/gitignore ~/.gitignore
    [ -f ~/.tigrc ] || ln -s {{ root }}/.tigrc ~/.tigrc
    [ -f ~/.dockerignore ] || ln -s {{ root }}/.dockerignore ~/.dockerignore
    [ -f ~/.ignore ] || ln -s {{ root }}/.ignore ~/.ignore
    ln -sfn {{ root }}/git/hooks ~/.config/git/hooks
    if defaults read -g AppleInterfaceStyle &>/dev/null; then \
        yq eval-all '. as $item ireduce ({}; . * $item)' {{ root }}/lazygit/config-base.yml {{ root }}/lazygit/themes/gruvbox-dark-hard.yml > ~/.config/lazygit/config.yml; \
    else \
        yq eval-all '. as $item ireduce ({}; . * $item)' {{ root }}/lazygit/config-base.yml {{ root }}/lazygit/themes/gruvbox-light-hard.yml > ~/.config/lazygit/config.yml; \
    fi

_sync-security:
    [ -f ~/.gnupg/gpg.conf ] || ln -s {{ root }}/gnupg/gpg.conf ~/.gnupg/gpg.conf
    [ -f ~/.gnupg/gpg-agent.conf ] || ln -s {{ root }}/gnupg/gpg-agent.conf ~/.gnupg/gpg-agent.conf
    [ -f ~/.ssh/config ] || ln -s {{ root }}/ssh/config ~/.ssh/config
    [ -S ~/.1password/agent.sock ] || ln -s ~/Library/Group\ Containers/2BUA8C4S2C.com.1password/t/agent.sock ~/.1password/agent.sock

_sync-ai:
    [ -f ~/.config/bat/config ] || ln -s {{ root }}/bat/config ~/.config/bat/config
    ln -sf {{ root }}/shared/AGENTS.md ~/AGENTS.md
    [ -f ~/.config/opencode/opencode.json ] || ln -s {{ root }}/opencode/opencode.json ~/.config/opencode/opencode.json
    ln -sf {{ root }}/shared/AGENTS.md ~/.config/opencode/AGENTS.md
    ln -sf {{ root }}/opencode/themes/gruvbox-dark-hard.json ~/.config/opencode/themes/gruvbox-dark-hard.json
    ln -sf {{ root }}/opencode/themes/gruvbox-light-hard.json ~/.config/opencode/themes/gruvbox-light-hard.json
    ln -sf {{ root }}/claude/CLAUDE.md ~/.claude/CLAUDE.md
    [ -f ~/.claude/settings.json ] || ln -s {{ root }}/claude/settings.json ~/.claude/settings.json
    ln -sf {{ root }}/claude/statusline.sh ~/.claude/hooks/statusline.sh
    [ -f ~/.codex/config.toml ] || ln -s {{ root }}/codex/config.toml ~/.codex/config.toml
    ln -sf {{ root }}/shared/AGENTS.md ~/.codex/AGENTS.md
    [ -f ~/.cc-safety-net/config.json ] || ln -s {{ root }}/cc-safety-net/config.json ~/.cc-safety-net/config.json

_sync-lumen:
    ln -sf {{ root }}/lumen/lumen.config.json ~/.config/lumen/lumen.config.json

_sync-sesh:
    ln -sf {{ root }}/sesh/sesh.toml ~/.config/sesh/sesh.toml
    sesh completion fish > ~/.config/fish/completions/sesh.fish

_sync-misc:
    [ -f ~/.mitmproxy/config.yaml ] || ln -s {{ root }}/mitmproxy/config.yaml ~/.mitmproxy/config.yaml
    ln -sf /Applications/cmux.app/Contents/Resources/bin/cmux ~/.local/bin/cmux
    ln -sf /Applications/cmux.app/Contents/Resources/bin/claude ~/.local/bin/ccc
    [ -f ~/.hushlogin ] || ln -s {{ root }}/.hushlogin ~/.hushlogin
    [ -f ~/.psqlrc ] || ln -s {{ root }}/.psqlrc ~/.psqlrc

# SwiftBar (personal Brewfile): load plugins from the repo and start at login
_sync-swiftbar:
    #!/usr/bin/env bash
    set -euo pipefail
    [ -d /Applications/SwiftBar.app ] || { echo "SwiftBar.app not found, skipping"; exit 0; }
    defaults write com.ameba.SwiftBar PluginDirectory "{{ root }}/swiftbar"
    # Best effort: System Events access can be denied (TCC, SSH session)
    items=$(osascript -e 'tell application "System Events" to get the name of every login item' 2>/dev/null) || items=""
    [[ "$items" == *SwiftBar* ]] || \
        osascript -e 'tell application "System Events" to make login item at end with properties {path:"/Applications/SwiftBar.app", hidden:true}' >/dev/null 2>&1 || \
        echo "Warning: could not add SwiftBar as a login item; allow System Events access and re-run 'just sync'"

_sync-local:
    [ -f ~/.ssh/config.local ] || touch ~/.ssh/config.local
    [ -f ~/.gitconfig.local ] || touch ~/.gitconfig.local
    [ -f ~/.config/git/allowed_signers ] || touch ~/.config/git/allowed_signers
    [ -f ~/.config/fish/local.fish ] || touch ~/.config/fish/local.fish
    [ -f ~/.config/opencode/opencode.local.json ] || echo '{}' > ~/.config/opencode/opencode.local.json
    [ -f ~/.psqlrc.local ] || touch ~/.psqlrc.local

_sync-launchd:
    [ -f ~/Library/LaunchAgents/com.joaodrp.dark-notify.plist ] || ln -s {{ root }}/dark-notify.plist ~/Library/LaunchAgents/com.joaodrp.dark-notify.plist
    -launchctl load ~/Library/LaunchAgents/com.joaodrp.dark-notify.plist 2>/dev/null

_sync-permissions:
    gpgconf --kill dirmngr
    chown -R $USER ~/.gnupg/
    find ~/.gnupg -type f -exec chmod 600 {} \;
    find ~/.gnupg -type d -exec chmod 700 {} \;

_vim-plugins:
    [ -f ~/.vim/autoload/plug.vim ] || curl -fLo ~/.vim/autoload/plug.vim --create-dirs https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim
    vim +PlugInstall +qall

_tmux-plugins:
    [ -d ~/.tmux/plugins/tpm ] || git clone https://github.com/tmux-plugins/tpm ~/.tmux/plugins/tpm

_docker-completions:
    mkdir -p ~/.config/fish/completions
    @[ -f /Applications/Docker.app/Contents/Resources/etc/docker.fish-completion ] && \
        ln -sf /Applications/Docker.app/Contents/Resources/etc/docker.fish-completion ~/.config/fish/completions/docker.fish && \
        ln -sf /Applications/Docker.app/Contents/Resources/etc/docker-compose.fish-completion ~/.config/fish/completions/docker-compose.fish && \
        echo "Docker completions installed" || echo "Docker.app not found, skipping completions"

_yazi-flavors:
    ln -sfn {{ root }}/yazi/flavors/gruvbox-dark-hard.yazi ~/.config/yazi/flavors/gruvbox-dark-hard.yazi
    ln -sfn {{ root }}/yazi/flavors/gruvbox-light-hard.yazi ~/.config/yazi/flavors/gruvbox-light-hard.yazi
    ya pkg install

_npm-global:
    #!/usr/bin/env bash
    set -euo pipefail
    echo "Installing global npm packages..."
    grep -v '^#' {{ root }}/npm-global-packages.txt 2>/dev/null | grep -v '^$' | while read -r pkg; do
        npm list -g "$pkg" >/dev/null 2>&1 || npm install -g "$pkg"
    done
