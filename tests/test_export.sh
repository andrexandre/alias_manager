#!/bin/bash
# Tests for `am export`. Uses a fake `gh` and `gum` first on PATH and a temporary HOME.
# Never touches the real rc files, the real gh or any real gist (the id below is made up).
# Runs with am started from bash; if zsh is installed it runs again with am started from zsh.
AM="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/am"
SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
MODE="${AM_TEST_PARENT:-bash}"
ROOT=$(mktemp -d)
trap 'rm -rf "$ROOT"' EXIT
GISTID=00000000000000000000
pass=0; fail=0; skip=0
ORIGPATH="$PATH"

case "$(uname -s)" in
	MINGW*|MSYS*) RCNAME=.bashrc ;;
	*) [ "$MODE" = zsh ] && RCNAME=.zshrc || RCNAME=.bashrc ;;
esac

mkfake() {
	FAKEBIN="$ROOT/fakebin"; mkdir -p "$FAKEBIN"
	cat > "$FAKEBIN/gh" <<'GH'
#!/bin/bash
echo "gh $*" >> "$FAKE_GH_LOG"
case "$1 $2" in
	"auth status") [ "${FAKE_GH_AUTH:-1}" = 1 ] && exit 0; echo "You are not logged in" >&2; exit 1 ;;
	"gist view") [ "${FAKE_GH_FAIL_VIEW:-0}" = 1 ] && { echo "boom" >&2; exit 1; }
		cat "$FAKE_GH_CONTENT"; exit 0 ;;
	"gist edit") [ "${FAKE_GH_FAIL_EDIT:-0}" = 1 ] && { echo "boom" >&2; exit 1; }
		src="${@: -1}"; cp "$src" "$FAKE_GH_UPLOADED"; exit 0 ;;
esac
echo "unexpected gh call: $*" >&2; exit 2
GH
	printf '#!/bin/bash\nexit 0\n' > "$FAKEBIN/gum"
	chmod +x "$FAKEBIN/gh" "$FAKEBIN/gum"
	echo y > "$ROOT/yes.txt"
}

# new_case NAME : fresh HOME with an rc file, fake gist content, logs, isolated gh config
new_case() {
	T="$ROOT/$1"; mkdir -p "$T/home" "$T/tmp" "$T/home/ghcfg" "$T/home/xdg"
	export HOME="$T/home" TMPDIR="$T/tmp" FAKE_GH_LOG="$T/gh.log" FAKE_GH_CONTENT="$T/gist.txt" FAKE_GH_UPLOADED="$T/uploaded.txt"
	export GH_CONFIG_DIR="$HOME/ghcfg" XDG_CONFIG_HOME="$HOME/xdg"
	unset GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN GH_HOST
	export FAKE_GH_AUTH=1 FAKE_GH_FAIL_VIEW=0 FAKE_GH_FAIL_EDIT=0
	STDIN="$ROOT/yes.txt"
	: > "$FAKE_GH_LOG"
	printf '#My custom aliases\nalias old1=%s\n' "'echo old'" > "$FAKE_GH_CONTENT"
	cat > "$HOME/$RCNAME" <<'RC'
# some comment that must not be exported
export EDITOR=vim
export PATH="$HOME/bin:$PATH"
alias ll='ls -la'
alias gs='git status'
greet() {
	echo "hello $1"
}
other_setting=1
RC
	PATH="$FAKEBIN:$ORIGPATH"
}
run() {
	if [ "$MODE" = zsh ]; then
		OUT=$(zsh -c 'bash "$0" "$@"; exit $?' "$AM" "$@" 2>&1 < "$STDIN"); RC=$?
	else
		OUT=$(bash "$AM" "$@" 2>&1 < "$STDIN"); RC=$?
	fi
}
ok() { pass=$((pass+1)); echo "PASS: $1"; }
bad() { fail=$((fail+1)); echo "FAIL: $1"; [ -n "$OUT" ] && echo "   output: $(echo "$OUT" | head -8 | tr '\n' '|' | cut -c1-400)"; }
skipped() { skip=$((skip+1)); echo "SKIP: $1"; }
check() { local d="$1"; shift; if "$@"; then ok "$d"; else bad "$d"; fi; }
no_edit() { ! grep -q "gist edit" "$FAKE_GH_LOG"; }
did_edit() { grep -q "gist edit" "$FAKE_GH_LOG"; }
out_has() { grep -qF -- "$1" <<<"$OUT"; }
out_lacks() { ! grep -qF -- "$1" <<<"$OUT"; }
up_has() { grep -qF -- "$1" "$FAKE_GH_UPLOADED" 2>/dev/null; }
up_lacks() { [ -f "$FAKE_GH_UPLOADED" ] && ! grep -qF -- "$1" "$FAKE_GH_UPLOADED"; }
nonzero() { [ "$RC" -ne 0 ]; }
zero() { [ "$RC" -eq 0 ]; }
tmp_clean() { [ -z "$(ls -A "$TMPDIR")" ]; }
has_backup() { ls "$HOME"/.local/share/alias_manager/backups/* >/dev/null 2>&1; }
no_backup() { ! has_backup; }
rc_append() { cat >> "$HOME/$RCNAME"; }

export RCNAME
mkfake
echo "== mode: am started from $MODE, rc file $RCNAME =="

# 1 gh missing (never run if a real gh could be found on the bare PATH)
new_case t1; mkdir -p "$ROOT/nogh"; printf '#!/bin/bash\nexit 0\n' > "$ROOT/nogh/gum"; chmod +x "$ROOT/nogh/gum"
if PATH=/usr/bin:/bin command -v gh >/dev/null 2>&1; then
	skipped "gh missing: a real gh exists in /usr/bin:/bin on this machine, test not run"
else
	PATH="$ROOT/nogh:/usr/bin:/bin"; run export $GISTID
	check "gh missing: fails" nonzero
	check "gh missing: clear message" out_has "GitHub CLI (gh) is not installed"
	check "gh missing: no gh calls" test ! -s "$FAKE_GH_LOG"
fi

# 2 not logged in
new_case t2; FAKE_GH_AUTH=0; run export $GISTID
check "not logged in: fails" nonzero
check "not logged in: clear message" out_has "not logged in"
check "not logged in: nothing uploaded" no_edit
check "not logged in: no gist view" bash -c '! grep -q "gist view" "$FAKE_GH_LOG"'

# 3 default gist (no argument): built-in id and .zshrc, only the fake gh is called
new_case t3; run export
check "no id: uses the built-in default gist and .zshrc" grep -qE "^gh gist view [0-9a-f]{20,40} -f \.zshrc --raw$" "$FAKE_GH_LOG"

# 4 invalid ids and unknown options
new_case t4; run export "abc;rm -rf"
check "invalid id rejected" nonzero
check "invalid id: no gh calls" test ! -s "$FAKE_GH_LOG"
run export "--evil"
check "option-like id rejected" nonzero
run export "../x"
check "path-like id rejected" nonzero
run export $GISTID --yes
check "--yes is not an option any more" nonzero
check "--yes: nothing uploaded, no gh calls" test ! -s "$FAKE_GH_LOG"
run export $GISTID -y
check "-y is not an option any more" nonzero
run export $GISTID --file other.zsh
check "--file is not an option any more" nonzero
check "--file: no gh calls" test ! -s "$FAKE_GH_LOG"
new_case t4b
AM_GIST_ID=11111111111111111111 run export $GISTID
check "AM_GIST_ID is ignored" grep -q "gist view $GISTID " "$FAKE_GH_LOG"
mkdir -p "$HOME/.config/alias_manager"; printf 'gist_id=22222222222222222222\n' > "$HOME/.config/alias_manager/config"
: > "$FAKE_GH_LOG"; run export $GISTID
check "config file is ignored" grep -q "gist view $GISTID " "$FAKE_GH_LOG"
new_case t4c; run export "https://gist.github.com/someone/$GISTID"
check "gist URL accepted" grep -q "gist view $GISTID -f .zshrc" "$FAKE_GH_LOG"
new_case t4d; run export "https://gist.github.com/someone/$GISTID/raw/.zshrc"
check "raw gist URL accepted" grep -q "gist view $GISTID -f .zshrc" "$FAKE_GH_LOG"

# 5 happy path
new_case t5; run export $GISTID
check "happy: exit 0" zero
check "happy: gh gist edit call shape" grep -qE "^gh gist edit $GISTID -f \.zshrc .+" "$FAKE_GH_LOG"
check "happy: uploads alias" up_has "alias ll='ls -la'"
check "happy: uploads second alias" up_has "alias gs="
check "happy: uploads function" up_has 'echo "hello $1"'
check "happy: starts with header" bash -c 'head -1 "$FAKE_GH_UPLOADED" | grep -q "^#My custom aliases"'
check "happy: no EDITOR export" up_lacks EDITOR
check "happy: no PATH export" up_lacks PATH
check "happy: no other comment" up_lacks "must not be exported"
check "happy: no other_setting" up_lacks other_setting
check "happy: backup saved" has_backup
check "happy: backup has old gist content" bash -c 'grep -q "alias old1=" "$HOME"/.local/share/alias_manager/backups/*'
check "happy: backup name timestamped" bash -c 'ls "$HOME"/.local/share/alias_manager/backups/ | grep -qE "[0-9]{8}-[0-9]{6}"'
check "happy: rc file untouched by export" bash -c 'grep -q "must not be exported" "$HOME/$RCNAME" && grep -q "other_setting=1" "$HOME/$RCNAME"'
check "happy: temp folder removed" tmp_clean

# 6 diff shown
new_case t6; run export $GISTID
check "diff: shows removed old line" out_has "-alias old1='echo old'"
check "diff: shows added line" out_has "+alias ll='ls -la'"

# 7 confirmation: default no
new_case t7; STDIN=/dev/null; run export $GISTID
check "confirm: no answer (EOF) = no upload" no_edit
check "confirm: no backup when declined" no_backup
check "confirm: temp folder removed when declined" tmp_clean
new_case t7b; printf '\n' > "$T/enter.txt"; STDIN="$T/enter.txt"; run export $GISTID
check "confirm: Enter = no upload" no_edit
new_case t7c; printf 'n\n' > "$T/n.txt"; STDIN="$T/n.txt"; run export $GISTID
check "confirm: n = no upload" no_edit
new_case t7d; run export $GISTID
check "confirm: y = uploads" did_edit

# 8 secrets blocked. secret_case NAME, snippet on stdin appended to the rc (its first line is rc line 10)
secret_case() { new_case "$1"; rc_append; run export $GISTID; }
blocked() { # blocked DESC SECRET_VALUE : failed, nothing uploaded, value never printed
	check "$1: blocked" nonzero
	check "$1: nothing uploaded" no_edit
	[ -n "$2" ] && check "$1: value not printed" out_lacks "$2"
}
secret_case s1 <<'X'
alias gh_clone='git clone https://ghp_abcdefghijklmnopqrstuvwxyz0123456789@github.com/x/y'
X
blocked "secret github token in alias" ghp_abcdefghijklmnopqrstuvwxyz0123456789
check "secret: says --force" out_has "--force"
check "secret: no gist fetch before block" bash -c '! grep -q "gist view" "$FAKE_GH_LOG"'
check "secret: message uses the rc file line number (10)" out_has "line 10"
secret_case s2 <<'X'
deploy() {
	echo before
	export API_KEY=hunter2hunter2
	echo go
}
X
blocked "secret API_KEY in function" hunter2hunter2
check "secret: function secret reports rc line 12" out_has "line 12"
secret_case s3 <<'X'
alias db='mysql --password=SuperSecret1 -u root'
X
blocked "secret --password= in alias" SuperSecret1
secret_case s4 <<'X'
keyfn() {
	echo "-----BEGIN RSA PRIVATE KEY-----"
}
X
blocked "secret private key" ""
secret_case s5 <<'X'
setup() {
	export FOO=aB3dE5gH7jK9mN1pQ3sT5vX7zA9cE1
}
X
blocked "secret long random export" aB3dE5gH7jK9mN1pQ3sT5vX7zA9cE1
secret_case s6 <<'X'
alias aws_x='AWS_ACCESS_KEY_ID=AKIAABCDEFGHIJKLMNOP aws s3 ls'
X
blocked "secret AWS key" AKIAABCDEFGHIJKLMNOP
secret_case s7 <<'X'
alias tok='curl -H "Authorization: Bearer abcdef1234567890abcdef" x'
X
blocked "secret bearer" abcdef1234567890abcdef
secret_case m1 <<'X'
alias mysql1='mysql -u root -pHunter2pass'
X
blocked "secret mysql -pVALUE in alias" Hunter2pass
secret_case m2 <<'X'
dbf() {
	mysql -u root -pHunter2pass mydb
}
X
blocked "secret mysql -pVALUE in function" Hunter2pass
secret_case m3 <<'X'
alias ssh1='sshpass -p Hunter2pass ssh host'
X
blocked "secret sshpass -p VALUE" Hunter2pass
secret_case m4 <<'X'
alias cu='curl -u admin:Hunter2pass https://x.example'
X
blocked "secret curl -u user:pass" Hunter2pass
secret_case m5 <<'X'
alias gu='git clone https://bob:Hunter2pass@github.com/x/y'
X
blocked "secret ://user:pass@" Hunter2pass
secret_case m6 <<'X'
alias tk1='mytool --token abcd1234efgh'
X
blocked "secret --token VALUE" abcd1234efgh
secret_case m7 <<'X'
alias tk2='mytool --password Hunter2pass'
X
blocked "secret --password VALUE" Hunter2pass
secret_case m8 <<'X'
alias tk3='mytool --pass Hunter2pass'
X
blocked "secret --pass VALUE" Hunter2pass
secret_case m9 <<'X'
setup3() {
	export BLOB=QWxhZGRpbjpvcGVuIHNlc2FtZTEyMzQ1Njc4OQ==
}
X
blocked "secret base64 ending in = in export" QWxhZGRpbjpvcGVuIHNlc2FtZTEyMzQ1Njc4OQ
secret_case m10 <<'X'
alias dec='echo dGhpc2lzYXZlcnlsb25nYmFzZTY0c3RyaW5nMTIzNDU2 | base64 -d'
X
check "long random string in alias: only a warning, still uploads" did_edit
check "long random string in alias: warning shown" out_has "long random"

secret_case n1 <<'X'
alias gs2='git status -sb'
alias gl='git log --graph --oneline'
alias gp='git push origin HEAD'
alias dps="docker ps --format 'table {{.Names}}\t{{.Status}}'"
alias dcu='docker compose up -d --build'
alias lla='ls -lahF --color=auto'
alias pw='pwgen 20 1'
alias keygen='ssh-keygen -t ed25519'
alias tk='echo token expired'
alias gat='gh auth token'
alias cdp='cd /very/long/path/to/some/project/directory/src/main/java'
alias raw='curl https://raw.githubusercontent.com/user/repo/main/file.sh'
alias sha='git checkout 0123456789abcdef0123456789abcdef01234567'
alias pwd2='cat /etc/passwd'
alias sa='ssh-add'
alias mk='mkdir -pv'
alias cpp='cp -pr'
alias dru='docker run -u 1000:1000 alpine'
alias bypass1='echo bypass=true'
setup2() {
	export EDITOR=vim
	export PAGER=less
}
X
check "no false positives on normal aliases: exit 0" zero
check "no false positives: uploaded" did_edit
check "no false positives: no warning either" out_lacks "long random"
check "no false positives: all lines uploaded" up_has "alias dru='docker run -u 1000:1000 alpine'"

new_case s9; echo 'export GITHUB_TOKEN=ghp_abcdefghijklmnopqrstuvwxyz0123456789' >> "$HOME/$RCNAME"; run export $GISTID
check "secret outside aliases/functions: not blocking" zero
check "secret outside aliases/functions: absent from upload" up_lacks ghp_

# --force is the only escape
new_case s10b; echo "alias gh_clone='git clone https://ghp_abcdefghijklmnopqrstuvwxyz0123456789@github.com/x/y'" >> "$HOME/$RCNAME"; run export $GISTID --force
check "secret: --force uploads" did_edit
check "secret: --force warns" out_has "WARNING"
new_case s10c; echo "alias gh_clone='git clone https://ghp_abcdefghijklmnopqrstuvwxyz0123456789@github.com/x/y'" >> "$HOME/$RCNAME"; STDIN=/dev/null; run export $GISTID --force
check "secret: --force still asks for confirmation" no_edit

# 9 function end detection: later lines must never be uploaded
LATER_CHECKS() { # NAME FUNCNAME
	check "$1: succeeds" zero
	check "$1: function uploaded" up_has "$2"
	check "$1: later export not uploaded" up_lacks WORK_VPN_HOST
	check "$1: later source not uploaded" up_lacks "source /dev/null"
	check "$1: later PATH not uploaded" up_lacks PATH
}
brace_case() { # NAME ; snippet on stdin, then lines that must never be uploaded
	new_case "$1"; rc_append
	cat >> "$HOME/$RCNAME" <<'X'
export WORK_VPN_HOST=vpn.example.com
source /dev/null
export PATH="$HOME/later:$PATH"
X
	run export $GISTID
}
brace_case b1 <<'X'
tabclose() {
	echo hi
	}
X
LATER_CHECKS "tab-indented closing brace" tabclose
brace_case b2 <<'X'
spaceclose() {
    echo hi
    }
X
LATER_CHECKS "space-indented closing brace" spaceclose
brace_case b3 <<'X'
varfn() {
	echo "${HOME}/x ${USER:-nobody}"
}
X
LATER_CHECKS "\${VAR} in body" varfn
brace_case b4 <<'X'
nestfn() {
	if [ -z "$1" ]; then { echo a; }; fi
	{
		echo b
	}
	for i in 1 2; do
		echo $i
	done
}
X
LATER_CHECKS "nested if and braces" nestfn
check "nested if and braces: whole body uploaded" up_has "echo b"
brace_case b5 <<'X'
heredocfn() {
	cat <<EOF
}
text }
EOF
	echo after
}
X
LATER_CHECKS "heredoc containing }" heredocfn
check "heredoc containing }: whole body uploaded" up_has "echo after"
brace_case b6 <<'X'
oneline() { echo hi; }
nextline()
{
	echo two
}
X
LATER_CHECKS "one-line and brace-on-next-line functions" nextline
check "one-line function uploaded" up_has "oneline() { echo hi; }"
# a function whose end cannot be found: stop, upload nothing, say why
new_case b7; rc_append <<'X'
broken() {
	echo never closed
X
run export $GISTID
check "unterminated function: fails" nonzero
check "unterminated function: nothing uploaded" no_edit
check "unterminated function: says why" out_has "closing brace"
check "unterminated function: names the function" out_has "broken"
check "unterminated function: temp folder removed" tmp_clean

# 10 failures upload nothing
new_case f1; FAKE_GH_FAIL_VIEW=1; run export $GISTID
check "view fails: nonzero" nonzero
check "view fails: nothing uploaded" no_edit
new_case f2; FAKE_GH_FAIL_EDIT=1; run export $GISTID
check "edit fails: nonzero" nonzero
check "edit fails: backup still kept" has_backup
new_case f3; : > "$HOME/.local"; run export $GISTID
check "backup fails: nonzero" nonzero
check "backup fails: nothing uploaded" no_edit
new_case f4; printf '# nothing here\nexport A=1\n' > "$HOME/$RCNAME"; run export $GISTID
check "no aliases/functions: nothing uploaded" no_edit
new_case f5; rm "$HOME/$RCNAME"; run export $GISTID
check "missing rc: nothing uploaded" no_edit

# 11 identical content
new_case i1; run export $GISTID
cp "$FAKE_GH_UPLOADED" "$FAKE_GH_CONTENT"; : > "$FAKE_GH_LOG"; run export $GISTID
check "identical: no upload" no_edit
check "identical: says up to date" out_has "up to date"
check "identical: temp folder removed" tmp_clean

# 12 originals still work
new_case o1; run
check "help: shows export" out_has "export"
check "help: mentions --force" out_has "--force"
check "help: no longer mentions --yes" out_lacks "--yes"
check "help: no longer mentions --file" out_lacks "--file"
new_case o2
if [ "$MODE" = zsh ]; then
	skipped "add: 'am add' under zsh is an older problem (declare -F), not part of this change"
	echo "alias hello='echo hi'" >> "$HOME/$RCNAME"
else
	run add hello 'echo hi'
	check "add still works" grep -q "^alias hello='echo hi'" "$HOME/$RCNAME"
fi
run ls
check "ls still works" zero
run rm hello
check "rm still works" bash -c '! grep -q "alias hello=" "$HOME/$RCNAME"'
run bogus
check "invalid command message kept" out_has "Invalid command: bogus"

# 13 temp folder is removed when am is killed while waiting for the answer
new_case k1; cp "$HOME/$RCNAME" "$HOME/.bashrc"
if command -v mkfifo >/dev/null 2>&1; then
	mkfifo "$T/in"
	bash "$AM" export $GISTID < "$T/in" > "$T/out.txt" 2>&1 &
	kpid=$!
	exec 7> "$T/in"
	for _ in $(seq 1 100); do grep -q '\[y/N\]' "$T/out.txt" 2>/dev/null && break; sleep 0.1; done
	OUT=$(cat "$T/out.txt")
	check "killed: reached the question" out_has "[y/N]"
	check "killed: temp folder exists while waiting" bash -c '[ -n "$(ls -A "$TMPDIR")" ]'
	kill -TERM "$kpid" 2>/dev/null; wait "$kpid" 2>/dev/null; exec 7>&-
	check "killed: temp folder removed" tmp_clean
	check "killed: nothing uploaded" no_edit
else
	skipped "killed: mkfifo not available"
fi

# 14 speed: 200 alias/function lines
new_case p1
for i in $(seq 1 100); do echo "alias a$i='echo item $i'"; done | rc_append
for i in $(seq 1 25); do printf 'fn%s() {\n\techo one %s\n\techo two\n}\n' $i $i; done | rc_append
t0=$(date +%s); run export $GISTID; t1=$(date +%s)
echo "   (200 lines took $((t1 - t0)) s)"
check "speed: 200 lines exported in under 5 s" bash -c "[ $((t1 - t0)) -lt 5 ]"
check "speed: all lines uploaded" bash -c '[ "$(grep -c . "$FAKE_GH_UPLOADED")" -ge 200 ]'

echo; echo "== $MODE: passed: $pass  failed: $fail  skipped: $skip =="
status=0; [ "$fail" -eq 0 ] || status=1

# second pass with am started from zsh, when zsh is installed
if [ "$MODE" = bash ]; then
	if PATH="$ORIGPATH" command -v zsh >/dev/null 2>&1; then
		AM_TEST_PARENT=zsh bash "$SELF" || status=1
	else
		echo "SKIP: zsh is not installed, the zsh pass was not run"
	fi
fi
exit $status
