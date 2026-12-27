#!/usr/bin/env bash
# Applies the Grafana modules to the bench and checks what fires. Run up.sh first. The apply can only
# reach 127.0.0.1:13000, which is written into root/main.tf.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
work="${LIVE_DIR:-$here/.live}"
export TF_DATA_DIR="$work/terraform"
cd "$here/root"
terraform init -input=false -no-color >/dev/null
terraform plan -input=false -no-color -state="$work/terraform.tfstate" -out="$work/plan" | grep -E '^Plan|^No changes|^│|^Error' || true
terraform apply -input=false -no-color -state="$work/terraform.tfstate" "$work/plan" | grep -E '^Apply|Error'
python3 "$here/check.py"
