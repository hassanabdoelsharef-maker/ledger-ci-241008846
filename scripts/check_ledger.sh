#!/usr/bin/env bash

failures=0

check_structure() {
  local ok=1
  for dir in "batches" "scripts" "tests/sample_batches"; do
    if [[ ! -d "$dir" ]]; then
      echo "[FAIL] Missing required directory: $dir" >&2
      ok=0
    fi
  done

  if [[ ! -f "tests/expected_output.txt" ]]; then
    echo "[FAIL] Missing required file: tests/expected_output.txt" >&2
    ok=0
  fi

  if (( ok == 0 )); then
    failures=$((failures + 1))
  else
    echo "[PASS] Phase 1: Structure check passed."
  fi
}

check_scripts() {
  local ok=1
  local script first_line

  shopt -s nullglob
  for script in scripts/*.sh; do
    IFS= read -r first_line < "$script"
    if [[ "$first_line" != "#!/usr/bin/env bash" && "$first_line" != "#!/bin/bash" ]]; then
      echo "[FAIL] Invalid shebang in $script: $first_line" >&2
      ok=0
    fi

    if [[ ! -x "$script" ]]; then
      echo "[FAIL] Script is not executable: $script" >&2
      ok=0
    fi

    if ! bash -n "$script" 2>/dev/null; then
      echo "[FAIL] Syntax error in script: $script" >&2
      ok=0
    fi
  done
  shopt -u nullglob

  if (( ok == 0 )); then
    failures=$((failures + 1))
  else
    echo "[PASS] Phase 2: Script hygiene & syntax check passed."
  fi
}

check_secrets() {
  local matches
  matches=$(grep -rnE --exclude="check_ledger.sh" '(CARD_NUMBER|CVV|SECRET_KEY)=' batches/ scripts/ 2>/dev/null || true)

  if [[ -n "$matches" ]]; then
    echo "[FAIL] Potential secret detected:" >&2
    echo "$matches" >&2
    failures=$((failures + 1))
  else
    echo "[PASS] Phase 3: Secret scan passed."
  fi
}

check_batches() {
  local ok=1
  local csv_file line_num tx_id category status amount extra

  shopt -s nullglob
  for csv_file in batches/*.csv; do
    if [[ ! -s "$csv_file" ]]; then
      echo "[FAIL] Empty CSV file: $csv_file" >&2
      ok=0
      continue
    fi

    line_num=0
    while IFS=, read -r tx_id category status amount extra; do
      line_num=$((line_num + 1))
      tx_id="${tx_id%$'\r'}"
      category="${category%$'\r'}"
      status="${status%$'\r'}"
      amount="${amount%$'\r'}"
      extra="${extra%$'\r'}"

      [[ -z "$tx_id" && -z "$category" && -z "$status" && -z "$amount" && -z "$extra" ]] && continue

      if [[ -z "$tx_id" || -z "$category" || -n "$extra" ]]; then
        echo "[FAIL] Invalid column count/format in $csv_file at line $line_num" >&2
        ok=0
      fi

      if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
        echo "[FAIL] Invalid status '$status' in $csv_file at line $line_num" >&2
        ok=0
      fi

      if [[ ! "$amount" =~ ^[0-9]+$ ]]; then
        echo "[FAIL] Invalid amount '$amount' in $csv_file at line $line_num" >&2
        ok=0
      fi
    done < "$csv_file"
  done
  shopt -u nullglob

  if (( ok == 0 )); then
    failures=$((failures + 1))
  else
    echo "[PASS] Phase 4: CSV schema validation passed."
  fi
}

check_functional_test() {
  if diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt; then
    echo "[PASS] Phase 5: Functional test passed."
  else
    echo "[FAIL] Functional test output mismatch against expected_output.txt" >&2
    failures=$((failures + 1))
  fi
}

check_structure
check_scripts
check_secrets
check_batches
check_functional_test

if (( failures == 0 )); then
  echo "RESULT: ALL CHECKS PASSED!"
  exit 0
else
  echo "RESULT: $failures CHECK(S) FAILED!" >&2
  exit 1
fi
