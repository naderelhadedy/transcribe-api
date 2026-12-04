#!/usr/bin/env bash
# Stop hook: after Claude replies, warn if this project's EC2 instances are still running,
# so a forgotten GPU does not keep billing. Never blocks; stays silent if AWS can't be reached.

running=$(aws ec2 describe-instances --region us-east-1 \
  --filters "Name=tag:project,Values=transcribe-api" "Name=instance-state-name,Values=pending,running" \
  --query "Reservations[].Instances[].Tags[?Key=='Name'].Value[]" --output text 2>/dev/null) || exit 0

[ -z "$running" ] && exit 0

names=$(echo $running | sed 's/ /, /g')
jq -n --arg msg "AWS instances still running: $names (about \$1.05/h). Tear them down when you are done (docs/runbook.md, step 6)." \
  '{systemMessage: $msg}'
