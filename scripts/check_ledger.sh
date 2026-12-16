#!/usr/bin/env bash

failures=0

check_structure() {
  local directory
  printf 'Phase 1 - Structure\n'
  for directory in batches scripts tests/sample_batches; do
    if [[ ! -d "$directory" ]]; then
      printf '[FAIL] Missing directory: %s\n' "$directory" >&2
      (( failures += 1 ))
    fi
  done
  if [[ ! -f tests/expected_output.txt ]]; then
    printf '[FAIL] Missing tests/expected_output.txt\n' >&2
    (( failures += 1 ))
  fi
}

check_scripts() {
  local script first_line
  local -a scripts=(scripts/*.sh)
  printf 'Phase 2 - Script Hygiene & Syntax\n'
  if (( ${#scripts[@]} == 0 )); then
    printf '[FAIL] No shell scripts found in scripts/\n' >&2
    (( failures += 1 ))
  fi
  for script in "${scripts[@]}"; do
    first_line=''
    IFS= read -r first_line < "$script" || true
    if [[ "$first_line" != '#!/usr/bin/env bash' && "$first_line" != '#!/bin/bash' ]]; then
      printf '[FAIL] Invalid Bash shebang: %s\n' "$script" >&2
      (( failures += 1 ))
    fi
    if [[ ! -x "$script" ]]; then
      printf '[FAIL] Script is not executable: %s\n' "$script" >&2
      (( failures += 1 ))
    fi
    if ! bash -n "$script"; then
      printf '[FAIL] Bash syntax errors: %s\n' "$script" >&2
      (( failures += 1 ))
    fi
  done
}

check_secrets() {
  local scan_status
  printf 'Phase 3 - Secret Scan\n'
  grep -rnE --exclude="check_ledger.sh" 'CARD_NUMBER=|CVV=|SECRET_KEY=' batches/ scripts/
  scan_status=$?
  if (( scan_status == 0 )); then
    printf '[FAIL] Secret pattern detected in batches/ or scripts/\n' >&2
    (( failures += 1 ))
  elif (( scan_status != 1 )); then
    printf '[FAIL] Secret scan could not complete\n' >&2
    (( failures += 1 ))
  fi
}

check_batches() {
  local filepath tx_id category status amount extra line_number row
  local -a csv_files=(batches/*.csv) rows=()
  printf 'Phase 4 - CSV Schema Validation\n'
  if (( ${#csv_files[@]} == 0 )); then
    printf '[FAIL] No CSV files found in batches/\n' >&2
    (( failures += 1 ))
  fi
  for filepath in "${csv_files[@]}"; do
    if [[ ! -s "$filepath" ]]; then
      printf '[FAIL] Empty CSV file: %s\n' "$filepath" >&2
      (( failures += 1 ))
      continue
    fi
    # Raw rows also detect an empty fifth column (a trailing comma).
    mapfile -t rows < "$filepath"
    line_number=0
    while IFS=, read -r tx_id category status amount extra || [[ -n "$tx_id$category$status$amount$extra" ]]; do
      row="${rows[$line_number]}"
      (( line_number += 1 ))
      if [[ -z "$tx_id" || -z "$category" || -n "$extra" || "$row" == *,*,*,*,* ]]; then
        printf '[FAIL] %s:%d: expected exactly 4 columns with non-empty transaction ID and category\n' "$filepath" "$line_number" >&2
        (( failures += 1 ))
      fi
      if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
        printf '[FAIL] %s:%d: invalid status: %s\n' "$filepath" "$line_number" "$status" >&2
        (( failures += 1 ))
      fi
      if [[ ! "$amount" =~ ^[0-9]+$ ]]; then
        printf '[FAIL] %s:%d: invalid amount: %s\n' "$filepath" "$line_number" "$amount" >&2
        (( failures += 1 ))
      fi
    done < "$filepath"
  done
}

check_functional_test() {
  local generator_status
  printf 'Phase 5 - Automated Functional Test\n'
  # Process substitution alone does not propagate the generator's exit code.
  ./scripts/generate_ledger.sh tests/sample_batches > /dev/null
  generator_status=$?
  if (( generator_status != 0 )); then
    printf '[FAIL] Sample report generation failed (exit %d)\n' "$generator_status" >&2
    (( failures += 1 ))
  fi
  if ! diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt; then
    printf '[FAIL] Generated sample report differs from tests/expected_output.txt\n' >&2
    (( failures += 1 ))
  fi
}

shopt -s nullglob
check_structure
check_scripts
check_secrets
check_batches
check_functional_test

if (( failures == 0 )); then
  printf 'RESULT: ALL CHECKS PASSED!\n'
  exit 0
else
  printf 'RESULT: %d CHECK(S) FAILED!\n' "$failures" >&2
  exit 1
fi
