#!/usr/bin/env bash
# The only entry point to this root (module-standard MS-11, ADR-0003).
#
#   scripts/tf.sh <env> init [args]
#   scripts/tf.sh <env> validate [args]
#   scripts/tf.sh <env> plan [args]          writes <env>.tfplan unless args give -out; exit code
#                                            passes through, so -detailed-exitcode works
#   scripts/tf.sh <env> apply [planfile]     default <env>.tfplan; no var files (a saved plan
#                                            carries them)
#   scripts/tf.sh <env> output [args]
#
# It always passes envs/common.tfvars, envs/<env>.tfvars, -var environment=<env> and
# envs/<env>.gcs.tfbackend. TF_BACKEND_IMPERSONATE_SA, when set, overrides the backend's
# impersonated service account (CI sets it to the stack's own SA). It refuses the cases that
# quietly do damage:
#   64  usage: unknown environment, missing file, unknown command, extra apply arguments
#   78  unsafe configuration: local state present, backend prefix not ending in /<env>,
#       `environment` set in a tfvars file, or (plan and apply) a module from the module
#       repository that is not pinned to its own release tag
#   77  apply refused: outside CI without TF_BREAK_GLASS=1, or no saved plan
# These are sysexits.h codes, chosen because Terraform never uses them: with -detailed-exitcode,
# Terraform's 0, 1 and 2 (no changes, error, changes) pass through unchanged.
set -euo pipefail

usage() {
  echo "usage: scripts/tf.sh <env> <init|validate|plan|apply|output> [terraform args]" >&2
  exit 64
}
[[ $# -ge 2 ]] || usage
env="$1"
cmd="$2"
shift 2

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

case "$env" in
  local | test | dev | uat | staging | prod) ;;
  *)
    echo "tf.sh: unknown environment '$env'; expected local, test, dev, uat, staging or prod" >&2
    exit 64
    ;;
esac

backend="envs/${env}.gcs.tfbackend"
env_vars="envs/${env}.tfvars"
for f in envs/common.tfvars "$env_vars" "$backend"; do
  [[ -f "$f" ]] || {
    echo "tf.sh: missing $f" >&2
    exit 64
  }
done

if [[ -f terraform.tfstate ]]; then
  echo "tf.sh: refusing to run: terraform.tfstate exists here, so an earlier init fell back to" >&2
  echo "       local state. Move it aside, then run: scripts/tf.sh $env init" >&2
  exit 78
fi

prefix="$(sed -nE 's/^[[:space:]]*prefix[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$backend")"
if [[ "$prefix" != */"$env" ]]; then
  echo "tf.sh: $backend has prefix '$prefix'; it must end in /$env" >&2
  exit 78
fi

if grep -qE '^[[:space:]]*environment[[:space:]]*=' envs/common.tfvars "$env_vars"; then
  echo "tf.sh: 'environment' is set in a tfvars file; it comes from the command line only (MS-11.2)" >&2
  exit 78
fi

# MS-10.2: a module from the module repository is pinned to its own release tag,
# //modules/<provider>/<name>?ref=<provider>-<name>-vX.Y.Z. No ref, a branch, a commit or another
# module's tag is refused, because each of them plans code that was never released as that module.
# Relative paths, registries and every other repository are left alone.
modules_repo="github.com/CatylAI/terraform-modules"
check_module_sources() {
  local path_re='//modules/([a-z0-9]+)/([a-z0-9-]+)(\?(.*))?$' ref_re='&ref=([^&]*)'
  local version_re='^v[0-9]+\.[0-9]+\.[0-9]+$' repo_lc
  local f line label src norm query ref id want bad=0
  repo_lc="$(printf '%s' "$modules_repo" | tr '[:upper:]' '[:lower:]')"
  while IFS= read -r f; do
    while IFS='|' read -r line label src; do
      # GitHub ignores case, and the ssh form writes the host as github.com:<owner>.
      norm="$(printf '%s' "$src" | tr '[:upper:]' '[:lower:]' | sed 's#github\.com:#github.com/#')"
      case "$norm" in
        *"$repo_lc" | *"$repo_lc".git | *"$repo_lc"[/?]* | *"$repo_lc".git[/?]*) ;;
        *) continue ;;
      esac
      want="git::https://$modules_repo.git//modules/<provider>/<name>?ref=<provider>-<name>-vX.Y.Z"
      if [[ "$src" =~ $path_re ]]; then
        id="${BASH_REMATCH[1]}-${BASH_REMATCH[2]}"
        query="${BASH_REMATCH[4]}"
        want="git::https://$modules_repo.git//modules/${BASH_REMATCH[1]}/${BASH_REMATCH[2]}?ref=$id-vX.Y.Z"
        ref=""
        [[ "&$query" =~ $ref_re ]] && ref="${BASH_REMATCH[1]}"
        [[ "$ref" == "$id-v"* && "${ref#"$id-"}" =~ $version_re ]] && continue
      fi
      echo "tf.sh: ${f#./}:$line: module \"$label\" is not pinned to its release tag (MS-10.2):" >&2
      echo "         source = \"$src\"" >&2
      echo "       pin the module's own tag, where X.Y.Z is one of its releases:" >&2
      echo "         source = \"$want\"" >&2
      bad=1
    done < <(awk '
      /^[[:space:]]*module[[:space:]]+"[^"]+"/ { label = $0; sub(/^[^"]*"/, "", label); sub(/".*/, "", label) }
      /^[[:space:]]*source[[:space:]]*=[[:space:]]*"/ {
        src = $0; sub(/^[^"]*"/, "", src); sub(/".*/, "", src)
        printf "%s|%s|%s\n", NR, (label == "" ? "?" : label), src
      }' "$f")
  done < <(find . -name .terraform -prune -o -type f -name '*.tf' -print | sort)
  [[ "$bad" == 0 ]] || exit 78
}

var_args=("-var-file=envs/common.tfvars" "-var-file=$env_vars" "-var=environment=$env")
plan_file="${env}.tfplan"

init() {
  local sa_arg=()
  [[ -n "${TF_BACKEND_IMPERSONATE_SA:-}" ]] && sa_arg=("-backend-config=impersonate_service_account=$TF_BACKEND_IMPERSONATE_SA")
  terraform init -reconfigure -input=false "-backend-config=$backend" ${sa_arg[@]+"${sa_arg[@]}"} "$@"
}

case "$cmd" in
  init) init "$@" ;;
  validate) terraform validate "$@" ;;
  plan)
    check_module_sources
    init >/dev/null
    out_arg=("-out=$plan_file")
    for a in "$@"; do [[ "$a" == -out=* ]] && out_arg=(); done
    terraform plan -input=false "${var_args[@]}" ${out_arg[@]+"${out_arg[@]}"} "$@"
    ;;
  apply)
    if [[ "${CI:-}" != "true" && "${TF_BREAK_GLASS:-}" != "1" ]]; then
      echo "tf.sh: apply runs in CI. A break-glass apply needs TF_BREAK_GLASS=1 and a record of why." >&2
      exit 77
    fi
    [[ $# -le 1 ]] || {
      echo "tf.sh: apply takes at most one argument, the plan file" >&2
      exit 64
    }
    check_module_sources
    plan_file="${1:-$plan_file}"
    [[ -f "$plan_file" ]] || {
      echo "tf.sh: no $plan_file; run: scripts/tf.sh $env plan" >&2
      exit 77
    }
    init >/dev/null
    terraform apply -input=false "$plan_file"
    ;;
  output)
    init >/dev/null
    terraform output "$@"
    ;;
  *) usage ;;
esac
