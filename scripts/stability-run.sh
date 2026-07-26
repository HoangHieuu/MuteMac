#!/bin/zsh
set -euo pipefail

repo_dir="${0:A:h:h}"
duration_seconds="${MICMUTE_STABILITY_DURATION_SECONDS:-86400}"
interval_seconds="${MICMUTE_STABILITY_INTERVAL_SECONDS:-60}"
timestamp="$(date -u +%Y%m%dT%H%M%SZ)"
output_path="${MICMUTE_STABILITY_OUTPUT:-$repo_dir/build/validation/stability-$timestamp.csv}"
executable_path="$repo_dir/build/MicMute.app/Contents/MacOS/MicMute"

if [[ ! "$duration_seconds" =~ '^[1-9][0-9]*$' ]]; then
  print -u2 "MICMUTE_STABILITY_DURATION_SECONDS must be a positive integer."
  exit 2
fi
if [[ ! "$interval_seconds" =~ '^[1-9][0-9]*$' ]]; then
  print -u2 "MICMUTE_STABILITY_INTERVAL_SECONDS must be a positive integer."
  exit 2
fi
if [[ ! -x "$executable_path" ]]; then
  print -u2 "Build MicMute first with ./scripts/build-app.sh."
  exit 2
fi

pid="$(pgrep -f "$executable_path" | head -n 1 || true)"
if [[ -z "$pid" ]]; then
  print -u2 "MicMute is not running. Open build/MicMute.app, then start this monitor."
  exit 2
fi

mkdir -p "${output_path:h}"
print 'timestamp_utc,pid,rss_kb,physical_footprint_bytes,cpu_percent,elapsed' > "$output_path"
started_at="$(date +%s)"
ends_at=$((started_at + duration_seconds))

while (( $(date +%s) < ends_at )); do
  if ! kill -0 "$pid" 2>/dev/null; then
    print -u2 "MicMute exited before the stability interval completed."
    exit 1
  fi
  metrics="$(ps -o rss=,%cpu=,etime= -p "$pid" | awk '{$1=$1; print}')"
  if [[ -z "$metrics" ]]; then
    print -u2 "Could not sample MicMute process $pid."
    exit 1
  fi
  rss_kb="${metrics%% *}"
  remaining="${metrics#* }"
  cpu_percent="${remaining%% *}"
  elapsed="${remaining##* }"
  physical_bytes="$(footprint -p "$pid" -f bytes --noCategories \
    | awk '/phys_footprint:/ { print $2; exit }')"
  if [[ ! "$physical_bytes" =~ '^[0-9]+$' ]]; then
    print -u2 "Could not read MicMute physical footprint."
    exit 1
  fi
  print "$(date -u +%Y-%m-%dT%H:%M:%SZ),$pid,$rss_kb,$physical_bytes,$cpu_percent,$elapsed" \
    >> "$output_path"
  sleep "$interval_seconds"
done

if ! kill -0 "$pid" 2>/dev/null; then
  print -u2 "MicMute exited at the end of the stability interval."
  exit 1
fi

awk -F, 'NR > 1 { if ($3 > max_rss) max_rss=$3; if ($4 > max_phys) max_phys=$4; if ($5 > max_cpu) max_cpu=$5 }
  END { printf "Samples: %d\nPeak physical footprint: %.2f MB\nPeak RSS: %.2f MB\nPeak sampled CPU: %.2f%%\n", NR-1, max_phys/1048576, max_rss/1024, max_cpu }' \
  "$output_path"
print "Evidence: $output_path"
