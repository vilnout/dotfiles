#!/usr/bin/env bash

# === Config ===
HOSTS=("8.8.8.8" "1.1.1.1" "9.9.9.9")
SYMBOLS=("▁" "▂" "▃" "▆" "█")    # Or use "░", "▒", "▓", "█"
vpn_symbol="%{F#50fa7b}%{F-}"   # Green locked icon
novpn_symbol="%{F#ff5555}%{F-}" # Red unlocked icon
blocks=(▁ ▂ ▃ ▄ ▅ ▆ ▇ █)
GREEN_MAX=50
YELLOW_MAX=100
ORANGE_MAX=200
INTERVAL=1
HISTORY_LIMIT=30
HOST_DISP_LIM=5

# === Runtime State ===
CMD_FILE="/tmp/pingbar_cmd.txt"
POPUP_FILE="/tmp/pingbar_popup"
[[ -f "$CMD_FILE" ]] || echo "" >"$CMD_FILE"

declare -A success fail history
active=0
host_disp=0
show_mode="vpn" # vpn or novpn

ping_time() {
  if [[ "$1" == "vpn" ]]; then
    vpn_out=$(ping -c 1 -W 1 "$2" 2>&1)
  else
    vpn_out=$(mullvad-exclude ping -c 1 -W 1 "$2" 2>&1)
  fi
  if [[ $? -eq 0 && "$vpn_out" =~ time=([0-9.]+) ]]; then
    vpn_time="${BASH_REMATCH[1]}"
  else
    vpn_time=""
  fi
  echo $vpn_time
}

# Main loop
while true; do
  # Read command from temp file
  if [[ -s "$CMD_FILE" ]]; then
    cmd=$(cat "$CMD_FILE")
    case "$cmd" in
    toggle-host)
      active=$(((active + 1) % ${#HOSTS[@]}))
      host_disp=0
      ;;
    toggle-mode)
      [[ "$show_mode" == "vpn" ]] && show_mode="novpn" || show_mode="vpn"
      ;;
    reset)
      for h in "${HOSTS[@]}"; do
        for j in "vpn_" "novpn_"; do
          history["$j$h"]=""
          success["$j$h"]=0
          fail["$j$h"]=0
        done
      done
      ;;
    esac
    echo "" >"$CMD_FILE"
  fi
  host="${HOSTS[$active]}"
  now=$(date "+%H:%M:%S")

  # Ping VPN
  vpn_time=$(ping_time "vpn" "$host")
  key_vpn="vpn_$host"
  if [[ -z "$vpn_time" ]]; then
    ((fail[$key_vpn]++))
    history[$key_vpn]+="-1 "
  else
    ((success[$key_vpn]++))
    history[$key_vpn]+="${vpn_time%.*} "
  fi

  # Ping No-VPN (via mullvad-exclude)
  no_time=$(ping_time "no_vpn" "$host")
  key_no="novpn_$host"
  if [[ -z "$no_time" ]]; then
    ((fail[$key_no]++))
    history[$key_no]+="-1 "
  else
    ((success[$key_no]++))
    history[$key_no]+="${no_time%.*} "
  fi

  # Trim to last history
  # echo "BEFORE : ${history[$key_no]}"
  # echo "BEFORE : ${history[$key_vpn]}"
  for key in "$key_vpn" "$key_no"; do
    vals=(${history[$key]})
    if ((${#vals[@]} > HISTORY_LIMIT)); then
      trimmed=("${vals[@]: -HISTORY_LIMIT}")
      history[$key]="${trimmed[*]} "
    fi
  done
  # echo "AFTER : ${history[$key_no]}"
  # echo "AFTER : ${history[$key_vpn]}"

  # Show selected mode
  key=""
  [[ "$show_mode" == "vpn" ]] && key="$key_vpn" || key="$key_no"
  vals=(${history[$key]})

  good_pings=()
  for v in "${vals[@]}"; do [[ "$v" =~ ^[0-9]+$ ]] && good_pings+=("$v"); done

  # Calculate scaling values
  min_ping=${good_pings[0]:-0}
  max_ping=${good_pings[0]:-0}
  avg=0

  if ((${#good_pings[@]} > 0)); then
    sum=0
    for val in "${good_pings[@]}"; do
      ((val < min_ping)) && min_ping=$val
      ((val > max_ping)) && max_ping=$val
      ((sum += val))
    done
    avg=$((sum / ${#good_pings[@]}))
  fi

  success_count=${success[$key]:-0}
  fail_count=${fail[$key]:-0}
  total=$((success_count + fail_count))
  loss="0.0"
  if ((total > 0)); then
    loss=$(awk -v f="$fail_count" -v t="$total" 'BEGIN { printf "%.1f", (f / t) * 100 }')
  fi

  # Sparkline block characters (▁ to █)
  max_block_index=$((${#blocks[@]} - 1))

  # Define outlier threshold (e.g., 2.5x average)
  outlier_cutoff=$((avg * 5 / 2))

  sparkline=""
  for val in "${vals[@]}"; do
    if ((val == -1)); then
      sparkline+="<span foreground='#ff5555'>${blocks[max_block_index]}</span>"
    elif ((val >= outlier_cutoff)); then
      sparkline+="▲" # squash outlier
    else
      # Normalize to block index
      scale=$((max_ping - min_ping))
      block_index=$((scale > 0 ? (val - min_ping) * max_block_index / scale : 0))
      ((block_index > max_block_index)) && block_index=$max_block_index
      # sparkline+="${blocks[block_index]}"
      sparkline+="<span foreground='#55ff55'>${blocks[block_index]}</span>"
    fi
  done

  # Icon and color
  if [[ "${vals[-1]}" -lt 0 || -z "${vals[-1]}" ]]; then
    icon=${SYMBOLS[0]}
    color="#ff5555"
    disp="%{F#ff4444}󰅖%{F-}"
    # disp="%{F#ff4444}%{F-}"
  else
    ping_val=${vals[-1]}
    disp="${ping_val}ms"
    if ((ping_val < GREEN_MAX)); then
      icon=${SYMBOLS[4]}
      color="#50fa7b"
    elif ((ping_val < YELLOW_MAX)); then
      icon=${SYMBOLS[3]}
      color="#f1fa8c"
    elif ((ping_val < ORANGE_MAX)); then
      icon=${SYMBOLS[2]}
      color="#ffb86c"
    else
      icon=${SYMBOLS[1]}
      color="#ff5555"
    fi
  fi

  # Tooltip output
  echo -e "Ping Monitor [$show_mode]
🖧 Host: $host
🕒 Time: $now

📶 Sparkline: $sparkline
📈 Avg Ping: ${avg} ms
🔺 Max: $( ((max_ping >= outlier_cutoff)) && echo "${max_ping} ms (clipped)" || echo "${max_ping} ms")
🟢 Success: ${success[$key]:-0}
🔴 Fail: ${fail[$key]:-0}
📉 Packet Loss: ${loss}%" >"$POPUP_FILE"

  # Output to Polybar
  mode_icon=$([[ "$show_mode" == "vpn" ]] && echo "$vpn_symbol" || echo "$novpn_symbol")
  result="${mode_icon} %{F$color}${icon}%{F-} $disp"
  if [[ $host_disp -lt $HOST_DISP_LIM ]]; then
    result="$result ($host)"
  fi
  echo "$result"
  ((host_disp++))

  sleep "$INTERVAL"
done
