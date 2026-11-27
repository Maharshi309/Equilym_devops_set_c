#!/usr/bin/env bash
#
# analyze_logs.sh - summarise an application access log.
#
# Usage:   scripts/analyze_logs.sh <path-to-access.log>
#
# Expected log line format:
#   <ISO8601> <HTTP_STATUS> <METHOD> <URL> duration_ms=<N>
#   2026-11-23T09:00:00Z 200 GET /healthz duration_ms=15
#
# Exit codes:
#   0  analysis completed
#   1  log file missing or unreadable
#   2  wrong usage (no argument given)

set -euo pipefail

readonly TOP_N=3

usage() {
    cat >&2 <<USAGE
Usage: ${0##*/} <path-to-access.log>

Prints total requests, status-class counts, the HTTP 5xx error rate and the
top ${TOP_N} most frequently requested routes.
USAGE
}

# ---- argument handling ---------------------------------------------------
if [[ $# -ne 1 ]]; then
    echo "ERROR: exactly one argument is required." >&2
    usage
    exit 2
fi

readonly LOG_FILE="$1"

if [[ ! -e "$LOG_FILE" ]]; then
    echo "ERROR: log file not found: ${LOG_FILE}" >&2
    exit 1
fi

if [[ ! -f "$LOG_FILE" ]]; then
    echo "ERROR: not a regular file: ${LOG_FILE}" >&2
    exit 1
fi

if [[ ! -r "$LOG_FILE" ]]; then
    echo "ERROR: log file is not readable: ${LOG_FILE}" >&2
    exit 1
fi

# ---- counts --------------------------------------------------------------
# Field 2 is the HTTP status code. Lines that do not carry a 3-digit status
# are ignored so a malformed trailing line cannot skew the totals.
total=$(awk '$2 ~ /^[0-9][0-9][0-9]$/ {n++} END {print n+0}' "$LOG_FILE")
count_2xx=$(awk '$2 ~ /^2[0-9][0-9]$/ {n++} END {print n+0}' "$LOG_FILE")
count_3xx=$(awk '$2 ~ /^3[0-9][0-9]$/ {n++} END {print n+0}' "$LOG_FILE")
count_4xx=$(awk '$2 ~ /^4[0-9][0-9]$/ {n++} END {print n+0}' "$LOG_FILE")
count_5xx=$(awk '$2 ~ /^5[0-9][0-9]$/ {n++} END {print n+0}' "$LOG_FILE")

if [[ "$total" -gt 0 ]]; then
    rate_5xx=$(awk -v e="$count_5xx" -v t="$total" 'BEGIN {printf "%.2f", (e*100)/t}')
    rate_4xx=$(awk -v e="$count_4xx" -v t="$total" 'BEGIN {printf "%.2f", (e*100)/t}')
else
    rate_5xx="0.00"
    rate_4xx="0.00"
fi

# ---- report --------------------------------------------------------------
echo "Access log analysis: ${LOG_FILE}"
echo "======================================================"
printf 'Total requests : %s\n' "$total"
printf 'HTTP 2xx       : %s\n' "$count_2xx"
printf 'HTTP 3xx       : %s\n' "$count_3xx"
printf 'HTTP 4xx       : %s  (%s%%)\n' "$count_4xx" "$rate_4xx"
printf 'HTTP 5xx       : %s  (%s%%)\n' "$count_5xx" "$rate_5xx"
echo
printf 'HTTP 5xx error rate: %s%%\n' "$rate_5xx"
echo
echo "Top ${TOP_N} routes (query strings removed, so /api/tracking?id=A and"
echo "?id=B are counted as the same route):"
echo "------------------------------------------------------"
if [[ "$total" -gt 0 ]]; then
    awk '$2 ~ /^[0-9][0-9][0-9]$/ {split($4, parts, "?"); print parts[1]}' "$LOG_FILE" \
        | sort \
        | uniq -c \
        | sort -rn \
        | head -n "$TOP_N" \
        | awk '{printf "  %-30s %s requests\n", $2, $1}'
else
    echo "  (no parsable requests found)"
fi

echo
echo "Status code breakdown:"
echo "------------------------------------------------------"
awk '$2 ~ /^[0-9][0-9][0-9]$/ {print $2}' "$LOG_FILE" \
    | sort \
    | uniq -c \
    | sort -rn \
    | awk '{printf "  HTTP %-6s %s requests\n", $2, $1}'
