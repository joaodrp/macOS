function upgrade -d "update and upgrade brew, fish, fisher and mac app store"
    echo ''
    echo (set_color --bold blue)':: Updating Homebrew'(set_color normal)
    brew update
    brew upgrade --greedy
    brew cleanup

    set -l repo (path dirname (path dirname (path dirname (path resolve (status filename)))))

    # Root daemons run root-owned copies (see `just daemons`); refresh them when Homebrew's differ
    set -l stale
    for d in tailscaled:/opt/homebrew/opt/tailscale/bin/tailscaled:com.tailscale.tailscaled ctrld:/opt/homebrew/opt/ctrld/bin/ctrld:ctrld
        set -l f (string split : $d)
        test -f /Library/LaunchDaemons/$f[3].plist; and test -x $f[2]; or continue
        if test -L /usr/local/bin/$f[1]; or not cmp -s $f[2] /usr/local/bin/$f[1]
            set -a stale $f[1]
        end
    end
    if set -q stale[1]
        echo ''
        echo (set_color --bold blue)":: Updating root daemons ($stale) (sudo)"(set_color normal)
        sudo /opt/homebrew/bin/just --justfile $repo/justfile daemons
    end

    # Keep the Control D profile's tailnet spoof rules in step with the tailnet (see `just controld-tailnet`)
    if command -q cdctl; and command -q tailscale
        echo ''
        echo (set_color --bold blue)':: Syncing tailnet names to Control D'(set_color normal)
        cdctl auth status -q --no-retry --timeout 5 >/dev/null 2>&1
        set -l auth $status
        if test $auth -eq 4
            echo (set_color yellow)'Skipped: cdctl is not signed in (cdctl auth login --token-stdin)'(set_color normal)
        else if test $auth -ne 0
            echo (set_color yellow)"Skipped: Control D API unreachable (cdctl exit $auth)"(set_color normal)
        else if not just --justfile $repo/justfile controld-tailnet
            echo (set_color yellow)'Skipped: Control D sync failed; rerun `just controld-tailnet`'(set_color normal)
        end
    end

    echo ''
    echo (set_color --bold blue)':: Updating Fish shell'(set_color normal)
    fisher update
    fish_update_completions

    echo ''
    echo (set_color --bold blue)':: Updating App Store apps'(set_color normal)
    mas upgrade

    echo ''
    echo (set_color --bold blue)':: Updating global npm packages'(set_color normal)
    npm update -g
end
