#!/usr/bin/env bash
set -u

cd "$(dirname "$0")" || exit 3

max_seconds="${1:-28800}"
deadline=$(( $(date +%s) + max_seconds ))
fault_domains=("" FAULT-DOMAIN-1 FAULT-DOMAIN-2 FAULT-DOMAIN-3)
wait_seconds=180
attempt=0

while [ "$(date +%s)" -lt "$deadline" ]; do
  fault_domain="${fault_domains[$((attempt % 4))]}"
  attempt=$((attempt + 1))
  args=(-auto-approve -input=false -no-color -lock-timeout=120s)
  if [ -n "$fault_domain" ]; then
    args+=(-var "dev_fault_domain=$fault_domain")
  fi

  output=$(terraform apply "${args[@]}" 2>&1)
  status=$?
  now=$(date '+%m-%d %H:%M:%S')

  if [ "$status" -eq 0 ]; then
    echo "[$now] 시도 $attempt (${fault_domain:-자동}): 생성 완료"
    exit 0
  fi

  if echo "$output" | grep -q 'Out of host capacity'; then
    echo "[$now] 시도 $attempt (${fault_domain:-자동}): 자리 없음"
  elif echo "$output" | grep -qE 'TooManyRequests|429-'; then
    echo "[$now] 시도 $attempt: 요청 과다, 15분 간격으로 늦춤"
    wait_seconds=900
  elif echo "$output" | grep -q 'Error acquiring the state lock'; then
    echo "[$now] 시도 $attempt: 다른 terraform 실행 중"
  else
    echo "[$now] 시도 $attempt (${fault_domain:-자동}): 다른 오류로 중단"
    echo "$output" | tail -25
    exit 2
  fi

  sleep $(( wait_seconds + RANDOM % 60 ))
  if [ "$wait_seconds" -lt 600 ]; then
    wait_seconds=$(( wait_seconds + 60 ))
  fi
done

echo "[$(date '+%m-%d %H:%M:%S')] $attempt번 시도 후 종료"
exit 1
