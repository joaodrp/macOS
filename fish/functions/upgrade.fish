function upgrade -d "update and upgrade brew, fish, fisher and mac app store"
    echo ''
    echo (set_color --bold blue)':: Updating Homebrew'(set_color normal)
    brew update
    brew upgrade --greedy
    brew cleanup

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
        set -l repo (path dirname (path dirname (path dirname (path resolve (status filename)))))
        sudo /opt/homebrew/bin/just --justfile $repo/justfile daemons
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
