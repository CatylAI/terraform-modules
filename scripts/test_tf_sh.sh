#!/usr/bin/env bash
# Tests templates/root-gcp/scripts/tf.sh against a stub `terraform` that records its arguments.
# Each case copies the template into a fresh temp dir, so cases cannot leak state into each other.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT # claude-allow-rm-rf: a mktemp dir this script created

stub_bin="$work/bin"
mkdir -p "$stub_bin"
cat >"$stub_bin/terraform" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$TF_STUB_LOG"
STUB
chmod +x "$stub_bin/terraform"

failures=0

# Called as $(fresh_root), i.e. in a subshell, so it must not rely on a counter: mktemp gives every
# case its own directory.
fresh_root() {
  local dir
  dir="$(mktemp -d "$work/case.XXXXXX")"
  cp -R "$repo/templates/root-gcp/." "$dir/"
  echo "$dir"
}

expect_exit() { # <description> <expected-exit> <root> <args...>
  local desc="$1" want="$2" root="$3"
  shift 3
  local log="$root/stub.log" got=0
  : >"$log"
  (cd "$root" && PATH="$stub_bin:$PATH" TF_STUB_LOG="$log" CI="${CI_OVERRIDE:-}" \
    TF_BACKEND_IMPERSONATE_SA="${SA_OVERRIDE:-}" scripts/tf.sh "$@") >/dev/null 2>"$root/stderr.log" || got=$?
  if [[ "$got" == "$want" ]]; then
    echo "ok    $desc"
  else
    echo "FAIL  $desc: exit $got, want $want"
    failures=$((failures + 1))
  fi
}

expect_log() { # <description> <root> <pattern>
  local desc="$1" root="$2" pattern="$3"
  if grep -qE -- "$pattern" "$root/stub.log"; then
    echo "ok    $desc"
  else
    echo "FAIL  $desc: no stub call matching /$pattern/ in:"
    sed 's/^/        /' "$root/stub.log"
    failures=$((failures + 1))
  fi
}

expect_stderr() { # <description> <root> <fixed string>
  local desc="$1" root="$2" text="$3"
  if grep -qF -- "$text" "$root/stderr.log"; then
    echo "ok    $desc"
  else
    echo "FAIL  $desc: stderr does not contain '$text':"
    sed 's/^/        /' "$root/stderr.log"
    failures=$((failures + 1))
  fi
}

# A root whose only module call has the given source (MS-10.2).
modules_repo="git::https://github.com/CatylAI/terraform-modules.git"
root_with_source() { # <source>
  local dir
  dir="$(fresh_root)"
  printf 'module "uploads" {\n  source = "%s"\n}\n' "$1" >"$dir/main.tf"
  echo "$dir"
}

r="$(fresh_root)"
expect_exit "rejects an environment outside the contract" 64 "$r" production plan
expect_exit "rejects a missing env file" 64 "$r" dev plan
expect_exit "rejects an unknown command" 64 "$r" uat destroy

r="$(fresh_root)"
expect_exit "plan succeeds for uat" 0 "$r" uat plan
expect_log "plan inits with the uat backend file" "$r" '^init -reconfigure -input=false -backend-config=envs/uat\.gcs\.tfbackend$'
expect_log "plan passes common, env and environment var" "$r" '^plan -input=false -var-file=envs/common\.tfvars -var-file=envs/uat\.tfvars -var=environment=uat -out=uat\.tfplan$'

r="$(fresh_root)"
touch "$r/terraform.tfstate"
expect_exit "refuses when local state exists" 78 "$r" uat plan

r="$(fresh_root)"
sed -i.bak 's#example-repo/example/uat#example-repo/example/prod#' "$r/envs/uat.gcs.tfbackend"
expect_exit "refuses a backend prefix for another environment" 78 "$r" uat plan

r="$(fresh_root)"
echo 'environment = "prod"' >>"$r/envs/uat.tfvars"
expect_exit "refuses environment set in tfvars" 78 "$r" uat plan

r="$(fresh_root)"
touch "$r/uat.tfplan"
CI_OVERRIDE="" expect_exit "refuses apply outside CI" 77 "$r" uat apply
CI_OVERRIDE="true" expect_exit "apply runs in CI with a saved plan" 0 "$r" uat apply
expect_log "apply uses the saved plan" "$r" '^apply -input=false uat\.tfplan$'

r="$(fresh_root)"
CI_OVERRIDE="true" expect_exit "refuses apply without a saved plan" 77 "$r" uat apply

r="$(fresh_root)"
touch "$r/custom.tfplan"
CI_OVERRIDE="true" expect_exit "apply accepts an explicit plan file" 0 "$r" uat apply custom.tfplan
expect_log "apply uses the explicit plan file and no var files" "$r" '^apply -input=false custom\.tfplan$'
CI_OVERRIDE="true" expect_exit "apply rejects extra arguments" 64 "$r" uat apply custom.tfplan -auto-approve

r="$(fresh_root)"
expect_exit "plan honours a caller -out" 0 "$r" uat plan -out=ci.tfplan -detailed-exitcode
expect_log "plan uses the caller -out only" "$r" '^plan -input=false -var-file=envs/common\.tfvars -var-file=envs/uat\.tfvars -var=environment=uat -out=ci\.tfplan -detailed-exitcode$'

r="$(fresh_root)"
SA_OVERRIDE="terraform-orders@acme-tf-seed.iam.gserviceaccount.com" expect_exit "init with a CI service account" 0 "$r" uat init
expect_log "init overrides the backend SA when TF_BACKEND_IMPERSONATE_SA is set" "$r" '^init -reconfigure -input=false -backend-config=envs/uat\.gcs\.tfbackend -backend-config=impersonate_service_account=terraform-orders@acme-tf-seed\.iam\.gserviceaccount\.com$'

pinned="$modules_repo//modules/gcp/gcs-bucket?ref=gcp-gcs-bucket-vX.Y.Z"
r="$(root_with_source "$modules_repo//modules/gcp/gcs-bucket")"
expect_exit "refuses a module source with no ref" 78 "$r" uat plan
expect_stderr "names the file, the line and the module" "$r" 'main.tf:2: module "uploads"'
expect_stderr "names the pinned form to use" "$r" "source = \"$pinned\""
[[ -s "$r/stub.log" ]] && {
  echo "FAIL  an unpinned source is refused before Terraform runs"
  failures=$((failures + 1))
}

r="$(root_with_source "$modules_repo//modules/gcp/gcs-bucket?ref=main")"
expect_exit "refuses ref=main" 78 "$r" uat plan
expect_stderr "ref=main names the pinned form to use" "$r" "source = \"$pinned\""
touch "$r/uat.tfplan"
CI_OVERRIDE="true" expect_exit "refuses ref=main on apply too" 78 "$r" uat apply
expect_exit "init is not held to the pin, so a root can be repaired" 0 "$r" uat init

r="$(root_with_source "$modules_repo//modules/gcp/gcs-bucket?ref=3d3c42e5aac5ba805825da76410c181273ba90b1")"
expect_exit "refuses a commit SHA" 78 "$r" uat plan

r="$(root_with_source "$modules_repo//modules/gcp/gcs-bucket?ref=gcp-secret-v0.1.1")"
expect_exit "refuses another module's tag" 78 "$r" uat plan
expect_stderr "another module's tag names this module's tag" "$r" "source = \"$pinned\""

for ref in gcp-gcs-bucket-v1 gcp-gcs-bucket-v1.2.3-rc1 gcp-gcs-bucket-vmain v1.2.3; do
  r="$(root_with_source "$modules_repo//modules/gcp/gcs-bucket?ref=$ref")"
  expect_exit "refuses ref=$ref, which is not a release tag" 78 "$r" uat plan
done

r="$(root_with_source "$modules_repo?ref=gcp-gcs-bucket-v0.3.1")"
expect_exit "refuses the repository root as a module" 78 "$r" uat plan
expect_stderr "the repository root names the general form" "$r" '//modules/<provider>/<name>?ref=<provider>-<name>-vX.Y.Z'

r="$(root_with_source "$modules_repo//modules/_internal/context?ref=gcp-gcs-bucket-v0.3.1")"
expect_exit "refuses an internal module, which has no release" 78 "$r" uat plan

r="$(root_with_source "git@github.com:catylai/terraform-modules.git//modules/gcp/gcs-bucket?ref=main")"
expect_exit "refuses ref=main over ssh, whatever the case of the owner" 78 "$r" uat plan

r="$(fresh_root)"
mkdir -p "$r/modules/storage"
printf 'module "bucket" {\n  source = "%s"\n}\n' "$modules_repo//modules/gcp/gcs-bucket?ref=main" >"$r/modules/storage/main.tf"
expect_exit "refuses an unpinned source in a local module of the root" 78 "$r" uat plan
expect_stderr "names the nested file" "$r" 'modules/storage/main.tf:2: module "bucket"'

r="$(root_with_source "$modules_repo//modules/gcp/gcs-bucket?ref=gcp-gcs-bucket-v0.3.1")"
expect_exit "accepts the module's own release tag" 0 "$r" uat plan
r="$(root_with_source "$modules_repo//modules/gcp/gcs-bucket?depth=1&ref=gcp-gcs-bucket-v10.20.30")"
expect_exit "accepts the tag beside another query parameter" 0 "$r" uat plan
r="$(root_with_source "git@github.com:CatylAI/terraform-modules.git//modules/github/repository-environment?ref=github-repository-environment-v0.2.1")"
expect_exit "accepts the module's own release tag over ssh" 0 "$r" uat plan

# Sources this rule does not cover: relative paths, registries and other repositories.
for src in ./modules/storage ../../modules/gcp/gcs-bucket hashicorp/consul/aws \
  "git::https://example.com/acme/terraform-modules.git//modules/gcp/gcs-bucket?ref=main" \
  "git::https://github.com/acme/terraform-modules.git//modules/gcp/gcs-bucket" \
  "git::https://github.com/CatylAI/terraform-modules-extra.git//modules/gcp/gcs-bucket?ref=main"; do
  r="$(root_with_source "$src")"
  expect_exit "leaves the source $src alone" 0 "$r" uat plan
done

r="$(root_with_source ../../modules/gcp/gcs-bucket)"
mkdir -p "$r/.terraform/modules/uploads"
printf '# source = "%s"\n' "$modules_repo//modules/gcp/gcs-bucket?ref=main" >>"$r/main.tf"
printf 'module "x" {\n  source = "%s"\n}\n' "$modules_repo//modules/gcp/gcs-bucket?ref=main" >"$r/.terraform/modules/uploads/main.tf"
expect_exit "ignores a commented-out source and Terraform's own module cache" 0 "$r" uat plan

r="$(fresh_root)"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >>"$TF_STUB_LOG"\n[[ "$1" == plan ]] && exit 2\nexit 0\n' >"$stub_bin/terraform"
expect_exit "plan passes terraform's exit code through (-detailed-exitcode 2 = changes)" 2 "$r" uat plan -detailed-exitcode

if [[ "$failures" -gt 0 ]]; then
  echo "tf.sh tests: $failures failed"
  exit 1
fi
echo "tf.sh tests: all passed"
