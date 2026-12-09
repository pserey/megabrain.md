#!/bin/sh
# megabrain sync trigger installer [G-12].
#
# Turns automatic sync on for this clone: sets `git config megabrain.sync
# auto` and registers an OS timer that runs `scripts/sync.sh --auto` every
# few minutes. Uninstalling removes the timer and turns the switch off.
#
#   Linux     a systemd user timer; cron where systemd is not available
#   macOS     a launchd agent
#   Windows   a Task Scheduler task, run hidden through Git for Windows' bash
#
# This is a managed file. It is replaced wholesale on upgrade, and local edits
# are overwritten -- they survive only in git history.
#
# Usage, from anywhere inside the instance:
#   scripts/sync-install.sh                 turn on, every 2 minutes
#   scripts/sync-install.sh --interval 5    turn on, every 5 minutes
#   scripts/sync-install.sh --status        show what is installed
#   scripts/sync-install.sh --uninstall     remove the timer and turn off
#
# Each instance gets its own timer, named after a checksum of its path, so
# several brains on one machine do not collide.

set -eu

action=install
interval=2
while [ $# -gt 0 ]; do
    case "$1" in
        --uninstall) action=uninstall; shift ;;
        --status) action=status; shift ;;
        --interval)
            [ $# -ge 2 ] || { echo "sync-install: --interval needs a number of minutes" >&2; exit 2; }
            interval=$2; shift 2
            ;;
        -h|--help) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
        *) echo "sync-install: unknown option $1 (try --help)" >&2; exit 2 ;;
    esac
done
case "$interval" in
    ''|*[!0-9]*|0) echo "sync-install: --interval must be a whole number of minutes" >&2; exit 2 ;;
esac

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(dirname -- "$script_dir")
sync_script="$root/scripts/sync.sh"
cd "$root"

info() { printf 'sync-install: %s\n' "$*"; }
die() { printf 'sync-install: %s\n' "$*" >&2; exit 1; }

[ -f "$sync_script" ] || die "no scripts/sync.sh in $root"
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "$root is not a git repository"

id=$(printf '%s' "$root" | cksum | cut -d' ' -f1)
name="megabrain-sync-$id"

case "$(uname -s)" in
    Linux) platform=linux ;;
    Darwin) platform=macos ;;
    MINGW*|MSYS*|CYGWIN*) platform=windows ;;
    *) die "no timer support for $(uname -s); run scripts/sync.sh from your own scheduler" ;;
esac

if [ "$platform" = linux ]; then
    if command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
        platform=systemd
    elif command -v crontab >/dev/null 2>&1; then
        platform=cron
    else
        die "neither a systemd user session nor crontab is available; run scripts/sync.sh from your own scheduler"
    fi
fi

# ---- systemd --------------------------------------------------------------

unit_dir="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"

systemd_install() {
    mkdir -p "$unit_dir"
    esc_root=$(printf '%s' "$root" | sed 's/%/%%/g')
    esc_path=$(printf '%s' "$PATH" | sed 's/%/%%/g')
    cat > "$unit_dir/$name.service" <<EOF
[Unit]
Description=megabrain sync for $esc_root

[Service]
Type=oneshot
Environment="PATH=$esc_path"
ExecStart=/bin/sh "$esc_root/scripts/sync.sh" --auto
EOF
    cat > "$unit_dir/$name.timer" <<EOF
[Unit]
Description=megabrain sync every $interval minutes for $esc_root

[Timer]
OnBootSec=1min
OnUnitActiveSec=${interval}min
Persistent=true

[Install]
WantedBy=timers.target
EOF
    systemctl --user daemon-reload
    systemctl --user enable --now "$name.timer" >/dev/null 2>&1 || die "systemctl could not enable $name.timer"
    info "installed the systemd user timer $name.timer"
    info "logs: journalctl --user -u $name.service"
}

systemd_uninstall() {
    systemctl --user disable --now "$name.timer" >/dev/null 2>&1 || true
    rm -f "$unit_dir/$name.service" "$unit_dir/$name.timer"
    systemctl --user daemon-reload
    info "removed the systemd user timer $name.timer"
}

systemd_status() {
    if [ -f "$unit_dir/$name.timer" ]; then
        info "systemd timer $name.timer: $(systemctl --user is-active "$name.timer" 2>/dev/null || true)"
    else
        info "no systemd timer installed for this instance"
    fi
}

# ---- cron -----------------------------------------------------------------

cron_line() {
    printf '*/%s * * * * /bin/sh "%s" --auto >/dev/null 2>&1 # %s\n' "$interval" "$sync_script" "$name"
}

# Read the whole table before writing it back, so the rewrite never races
# the read and every unrelated entry survives.
cron_others() {
    current=$(crontab -l 2>/dev/null || true)
    [ -z "$current" ] || printf '%s\n' "$current" | grep -v "# $name\$" || true
}

cron_install() {
    others=$(cron_others)
    { [ -z "$others" ] || printf '%s\n' "$others"; cron_line; } | crontab -
    info "installed a crontab entry tagged $name"
}

cron_uninstall() {
    others=$(cron_others)
    { [ -z "$others" ] || printf '%s\n' "$others"; } | crontab -
    info "removed the crontab entry tagged $name"
}

cron_status() {
    if crontab -l 2>/dev/null | grep -q "# $name\$"; then
        info "crontab entry $name: installed"
    else
        info "no crontab entry installed for this instance"
    fi
}

# ---- launchd --------------------------------------------------------------

label="megabrain.sync.$id"
plist="$HOME/Library/LaunchAgents/$label.plist"

xml() { printf '%s' "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'; }

launchd_install() {
    mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
    cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$label</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/sh</string>
    <string>$(xml "$sync_script")</string>
    <string>--auto</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>$(xml "$PATH")</string>
  </dict>
  <key>StartInterval</key>
  <integer>$((interval * 60))</integer>
  <key>RunAtLoad</key>
  <true/>
  <key>StandardErrorPath</key>
  <string>$(xml "$HOME/Library/Logs/$name.log")</string>
</dict>
</plist>
EOF
    uid=$(id -u)
    launchctl bootout "gui/$uid" "$plist" >/dev/null 2>&1 || true
    launchctl bootstrap "gui/$uid" "$plist" || die "launchctl could not load $plist"
    info "installed the launchd agent $label"
    info "logs: ~/Library/Logs/$name.log"
    case "$root" in
        "$HOME/Documents"*|"$HOME/Desktop"*|"$HOME/Downloads"*)
            info "warning: macOS blocks background jobs from reading ~/Documents, ~/Desktop and"
            info "~/Downloads unless /bin/sh is granted Full Disk Access; if the log shows"
            info "'Operation not permitted', move the brain or grant that access."
            ;;
    esac
}

launchd_uninstall() {
    launchctl bootout "gui/$(id -u)" "$plist" >/dev/null 2>&1 || true
    rm -f "$plist"
    info "removed the launchd agent $label"
}

launchd_status() {
    if [ -f "$plist" ]; then
        if launchctl print "gui/$(id -u)/$label" >/dev/null 2>&1; then
            info "launchd agent $label: loaded"
        else
            info "launchd agent $label: installed but not loaded"
        fi
    else
        info "no launchd agent installed for this instance"
    fi
}

# ---- Windows ----------------------------------------------------------------

# Task Scheduler cannot start bash without flashing a console window every
# few minutes, so the task runs a one-line VBScript launcher that starts
# Git for Windows' bash hidden. MSYS2_ARG_CONV_EXCL stops Git Bash from
# rewriting schtasks' /Flags into file paths.

win_dir() {
    base=${LOCALAPPDATA:-$HOME/AppData/Local}
    printf '%s/megabrain' "$(cygpath -u "$base")"
}

windows_install() {
    command -v cygpath >/dev/null 2>&1 || die "run this from Git Bash (Git for Windows)"
    bash_exe="$(cygpath -w /)"
    bash_exe="${bash_exe%\\}\\bin\\bash.exe"
    [ -f "$(cygpath -u "$bash_exe")" ] || die "Git for Windows' bash was not found at $bash_exe"
    dir=$(win_dir)
    mkdir -p "$dir"
    vbs="$dir/$name.vbs"
    script_mixed=$(cygpath -m "$sync_script")
    printf 'CreateObject("WScript.Shell").Run """%s"" ""%s"" --auto", 0, False\r\n' \
        "$bash_exe" "$script_mixed" > "$vbs"
    vbs_win=$(cygpath -w "$vbs")
    MSYS2_ARG_CONV_EXCL='*' schtasks /Create /F /SC MINUTE /MO "$interval" /TN "$name" \
        /TR "wscript.exe //B //Nologo \"$vbs_win\"" >/dev/null || die "schtasks could not create the task $name"
    info "installed the scheduled task $name"
}

windows_uninstall() {
    MSYS2_ARG_CONV_EXCL='*' schtasks /Delete /F /TN "$name" >/dev/null 2>&1 || true
    rm -f "$(win_dir)/$name.vbs"
    info "removed the scheduled task $name"
}

windows_status() {
    if MSYS2_ARG_CONV_EXCL='*' schtasks /Query /TN "$name" >/dev/null 2>&1; then
        info "scheduled task $name: installed"
    else
        info "no scheduled task installed for this instance"
    fi
}

# ---- dispatch ---------------------------------------------------------------

case "$platform" in
    systemd) prefix=systemd ;;
    cron) prefix=cron ;;
    macos) prefix=launchd ;;
    windows) prefix=windows ;;
esac

case "$action" in
    install)
        if ! git config --get user.name >/dev/null 2>&1 || ! git config --get user.email >/dev/null 2>&1; then
            info "warning: git user.name or user.email is not set; sync commits will fail until it is"
        fi
        if [ -z "$(git remote 2>/dev/null)" ]; then
            info "warning: this clone has no remote; sync will only commit locally until one is added"
        fi
        "${prefix}_install"
        git config megabrain.sync auto
        info "automatic sync is on for $root (git config megabrain.sync auto)"
        ;;
    uninstall)
        "${prefix}_uninstall"
        git config megabrain.sync off
        info "automatic sync is off for $root"
        ;;
    status)
        info "git config megabrain.sync: $(git config --get megabrain.sync 2>/dev/null || echo off)"
        "${prefix}_status"
        ;;
esac
