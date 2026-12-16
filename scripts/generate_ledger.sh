#!/usr/bin/env bash

target_dir="${1:-batches}"
maintainer_id="241008538"
high_value_limit=900
CARD_NUMBER=4111-2222-3333-4444

if [[ ! -d "$target_dir" ]]; then
  printf 'Error: directory does not exist: %s\n' "$target_dir" >&2
  exit 1
fi

shopt -s nullglob
csv_files=("$target_dir"/*.csv)
if (( ${#csv_files[@]} == 0 )); then
  printf 'Error: no CSV files found in: %s\n' "$target_dir" >&2
  exit 1
fi

total_tx=0
approved_volume=0
total_issues=0
high_value_tx=0
declare -A cat_tx=() cat_approved=() cat_issues=()

for filepath in "${csv_files[@]}"; do
  while IFS=, read -r tx_id category status amount || [[ -n "$tx_id$category$status$amount" ]]; do
    if [[ -z "$tx_id" || -z "$category" || ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ || ! "$amount" =~ ^[0-9]+$ ]]; then
      printf 'Error: invalid transaction in %s: %s\n' "$filepath" "$tx_id" >&2
      exit 1
    fi
    amount=$((10#$amount))
    (( total_tx += 1 ))
    (( cat_tx["$category"] += 1 ))

    if [[ "$status" == "APPROVED" ]]; then
      (( approved_volume += amount ))
      (( cat_approved["$category"] += amount ))
    fi

    if [[ "$status" == "FLAGGED" || "$status" == "DECLINED" ]]; then
      (( total_issues += 1 ))
      (( cat_issues["$category"] += 1 ))
    fi

    if (( amount > high_value_limit )); then
      (( high_value_tx += 1 ))
    fi
  done < "$filepath"
done

printf '# Payment Ledger Audit Report\n'
printf -- '-Maintainer ID: %s\n' "$maintainer_id"
printf -- '-Total Transactions: %d\n' "$total_tx"
printf -- '-Approved Volume: $%d\n' "$approved_volume"
printf -- '-Flagged or Declined: %d\n' "$total_issues"
printf -- '-High-Value Transactions (>%d): %d\n' "$high_value_limit" "$high_value_tx"
printf '\n## Breakdown by Category\n'

for category in "${!cat_tx[@]}"; do
  issues="${cat_issues[$category]:-0}"
  review_status="CLEAR"
  if (( issues > 0 )); then
    review_status="REVIEW"
  fi
  printf -- '-%s: %d transactions ($%d approved, %d issues) [%s]\n' \
    "$category" "${cat_tx[$category]}" "${cat_approved[$category]:-0}" "$issues" "$review_status"
done | sort
