#!/usr/bin/env bash
set -euo pipefail
umask 077
tmux -V
cfg="$HOME/.tmux.conf"
for p in "$cfg" "${XDG_CONFIG_HOME:-$HOME/.config}/tmux/tmux.conf" "$HOME/.config/tmux/tmux.conf"; do
  if [[ -e "$p" || -L "$p" ]]; then cfg="$p"; break; fi
done
echo "P16v config: $cfg"
[[ ! -L "$cfg" && ( ! -e "$cfg" || -f "$cfg" ) ]] || { echo "Check config path"; exit 1; }
d=$(mktemp -d "$HOME/.tmux-scroll.XXXXXXXX")
echo "P16v setup: $d"
cat > "$d/scroll.conf" <<'CONF'
set -g mouse on
set -g history-limit 50000
bind-key -n PageUp if-shell -F '#{alternate_on}' 'send-keys PageUp' 'copy-mode -u'
bind-key -T copy-mode q send-keys -X cancel
bind-key -T copy-mode-vi q send-keys -X cancel
CONF

probe() { tmux -S "$d/test.sock" "$@"; }
probe -f /dev/null new-session -d -s check 'sleep 30'
probe source-file "$d/scroll.conf"
[[ $(probe show-options -gv mouse) == on ]]
[[ $(probe show-options -gv history-limit) == 50000 ]]
probe list-keys -T root PageUp
probe kill-session -t check

n=$(wc -l < "$d/scroll.conf")
if [[ -f "$cfg" ]] && tail -n "$n" "$cfg" | cmp -s - "$d/scroll.conf"; then
  echo "Config already current"
else
  if [[ -f "$cfg" ]]; then
    cp -p "$cfg" "$d/before.conf"
    echo "Backup: $d/before.conf"
    cat "$cfg" > "$d/new.conf"
  fi
  printf '\n' >> "$d/new.conf"
  cat "$d/scroll.conf" >> "$d/new.conf"
  mv "$d/new.conf" "$cfg"
fi
tail -n "$n" "$cfg" | cmp - "$d/scroll.conf"
if tmux has-session 2>/dev/null; then
  tmux source-file "$d/scroll.conf"
  [[ $(tmux show-options -gv mouse) == on ]]
  if tmux has-session -t '=step103' 2>/dev/null; then
    tmux set-option -t step103 mouse on
    tmux display-message -p -t step103: 'session=#{session_name} mouse=#{mouse} mode=#{pane_mode} history=#{history_size}'
    [[ $(tmux show-options -v -t step103 mouse) == on ]]
  fi
fi
echo "STEP 103b TMUX PASS | mouse on | history 50000"
