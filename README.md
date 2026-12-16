# Alias manager
This script allows you to do all CRUD (create, read, update, and delete) operations on shell alias or functions on your `.shellrc` file

It executes functions based on the shell the script was executed

## Setup

```bash
git clone https://github.com/andrexandre/alias_manager ; ./alias_manager/am setup
```

## Usage
- `am add ALIAS_NAME [ALIAS_COMMAND]` - create alias
- `am ls [ALIAS_NAME/OPTION]` - list alias
- `am edit [ALIAS_NAME] [ALIAS_COMMAND]` - edit alias or .shellrc
- `am rm ALIAS_NAME` - remove alias
- `am export [GIST_ID/URL] [--force]` - export your aliases and functions to a GitHub gist (see below)
- `am update` - update alias manager
- `am setup` - setup alias manager

## Export

`am export [GIST_ID or gist URL] [--force]` uploads only the aliases (`alias x=...`) and top-level functions (`name() { ... }`) from your rc file to a gist with `gh gist edit`. Other lines of the rc file are never uploaded. Without an argument it uses the same gist and file (`.zshrc`) that `am import` reads.

- Needs the GitHub CLI (`gh`) installed and logged in (`gh auth status`); otherwise it stops with a message and does nothing.
- A function ends at the closing brace that matches its opening brace (indented or not). If that brace is missing, nothing is uploaded.
- Lines that look like secrets (token formats, passwords, API keys, private keys, bearer headers, `-pPASSWORD`, `-u user:pass`, `https://user:pass@host`, `--token VALUE`, long random `export VAR=...` values) block the export. The message gives the rc file's line numbers, not the values. `--force` exports anyway. Other long random-looking strings only give a warning.
- It shows a diff against the current gist and always asks `[y/N]` (default no).
- Before uploading, the current gist content is saved to `~/.local/share/alias_manager/backups/` with a timestamp.
- If any step fails nothing is uploaded.
- Tests: `bash tests/test_export.sh` (fake `gh`, temporary HOME; also runs with `am` started from zsh when zsh is installed).

## To-Do
- Change command documentation and implement -h flags for edit and ls
- Enchance info about success and failure of commands with gum
- Needs custom importation from cloud
