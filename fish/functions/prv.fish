# Source: https://github.com/fatih/dotfiles
function prv --description 'Open PR in browser'
    gh pr view --web $argv
end
