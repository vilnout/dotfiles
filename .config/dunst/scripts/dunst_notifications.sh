#!/bin/bash

function valid_number() {
  if [[ $1 =~ ^[0-9]+$ ]]; then
    return 0
  else
    return 1
  fi
}

function get_superscript() {
  sed 'y/0123456789/⁰¹²³⁴⁵⁶⁷⁸⁹/' <<<"$1"
}

INTERVAL=$1
EMPTY_NOTIFS=""
PENDING_NOTIFS=""
NOTIF_HISTORY=-1
[ "$INTERVAL" ] || INTERVAL=1

if ! valid_number $INTERVAL; then
  echo "ERROR: Please specify an integer sleep time"
  exit 1
fi

while :; do
  num_notif=$(dunstctl history | jq '.data[0] | length')
  if [[ num_notif -eq 0 ]]; then
    output="$EMPTY_NOTIFS"
  else
    num_notif_super=$(get_superscript $num_notif)
    output="$PENDING_NOTIFS $num_notif_super"
  fi
  # echo $output >$CACHE_DIR
  if [[ $num_notif -ne $NOTIF_HISTORY ]]; then
    echo $output
    NOTIF_HISTORY=$num_notif
  fi
  sleep $INTERVAL
done
