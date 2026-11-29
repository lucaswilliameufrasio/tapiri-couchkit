#!/bin/bash
set -euo pipefail
mode=${1-disable}
case "$#:$mode" in
  0:disable|1:disable|1:enable|1:preview) ;;
  *) echo 'Uso: apply.sh [disable|enable|preview]' >&2; exit 2 ;;
esac
cd "$(dirname "$0")"
[ ! -f ../.env ] || . ../.env
tv() { adb -s "${STICK:?defina STICK=ip:5555}" shell "$@" </dev/null | tr -d '\r'; }
umask 077
if [[ $mode != preview ]]; then
  serial=$(tv getprop ro.serialno)
  [[ $serial =~ ^[a-zA-Z0-9_-]+$ ]] || { echo 'Não foi possível identificar a TV.' >&2; exit 1; }
  dir="${XDG_STATE_HOME:-$HOME/.local/state}/couchkit/$serial"
  mkdir -p "$dir"
  exec 9>"$dir/lock"
  flock -x 9
  state="$dir/debloat"
fi
if [[ $mode != enable ]]; then
  enabled=$(tv pm list packages -e --user 0)
  disabled=$(tv pm list packages -d --user 0)
  while read -r pkg; do
    if grep -Fxq "package:$pkg" <<<"$enabled"; then
      echo "$pkg: ativo"
    elif grep -Fxq "package:$pkg" <<<"$disabled"; then
      echo "$pkg: desativado"
    else
      echo "$pkg: ausente"
    fi
  done < debloat-list.txt
  if [[ $mode == preview ]]; then
    exit 0
  fi
fi
if [[ $mode == disable && ! -f $state ]]; then
  tmp=$(mktemp "$dir/debloat.XXXXXX")
  trap 'rm -f "$tmp"' EXIT
  while read -r pkg; do
    if grep -Fxq "package:$pkg" <<<"$enabled"; then
      info=$(tv dumpsys package "$pkg")
      old=$(sed -nE 's/^ *User 0:.* enabled=([0-9]+).*/\1/p' <<<"$info")
      case "$old" in
        0) echo "default-state $pkg" >>"$tmp" ;;
        1) echo "enable $pkg" >>"$tmp" ;;
        *) echo "Estado desconhecido: $pkg" >&2; exit 1 ;;
      esac
    fi
  done < debloat-list.txt
  for key in window_animation_scale transition_animation_scale animator_duration_scale; do
    value=$(tv settings get global "$key")
    [[ $value == null || $value =~ ^[0-9]+([.][0-9]+)?$ ]] || exit 1
    echo "setting $key $value" >>"$tmp"
  done
  mv "$tmp" "$state"
fi
[[ -f $state ]] || { echo 'Nenhum ajuste salvo para esta TV.'; exit 0; }
while read -r action name value; do
  if [[ $action == setting ]]; then
    if [[ $mode == disable ]]; then
      tv settings put global "$name" 0.5
    elif [[ $value == null ]]; then
      tv settings delete global "$name"
    else
      tv settings put global "$name" "$value"
    fi
  elif [[ $mode == disable ]]; then
    tv pm disable-user --user 0 "$name"
  else
    tv pm "$action" --user 0 "$name"
  fi
done < "$state"
if [[ $mode == enable ]]; then
  rm "$state"
fi
