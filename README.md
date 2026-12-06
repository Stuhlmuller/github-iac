# GitHub Infrastructure as Code

OpenTofu modules and Terragrunt configuration for the `Stuhlmuller` GitHub organization.

## Layout

- `Stuhlmuller/`: organization configuration and the deployable Terragrunt unit.
- `modules/github_repositories/`: repositories, rulesets, default branches, and protected Actions environments.
- `root.hcl`: encrypted S3 state backend configuration.

## Development

Tool versions are pinned in `mise.toml`.

```bash
terragrunt hcl fmt --check --diff
tofu fmt -check -recursive
```

Pull requests run unprivileged validation only. Pull-request code receives no AWS
credentials, GitHub App private key, or organization-write token.

## Public control-plane security

The GitHub provider does not expose organization code-security configurations.
The repository therefore owns one narrow API reconciler for `homelab` and
`github-iac`:

```bash
bash Stuhlmuller/security-configurations/reconcile-public-control-plane.sh --check
bash Stuhlmuller/security-configurations/reconcile-public-control-plane.sh --apply
```

The configuration enables secret scanning, push protection, non-provider
patterns, validity checks, private vulnerability reporting, the dependency
graph, and Dependabot alerts. Custom CodeQL remains workflow-owned. Actions are
restricted to the repository's exact action allowlist, full commit SHA pins,
read-only default tokens, approval for every external contributor, and one-day
log retention. Newly published releases are immutable. The organization ruleset
`public-release-tags` prevents updates or deletion of every tag in both public
control-plane repositories without bypass actors. The ten releases predating
this policy have no assets; their tags are protected, but their release notes
remain mutable because GitHub cannot make existing releases immutable without
republishing them. Renovate owns update pull requests, so automatic Dependabot
updates remain disabled.

The script requires an authenticated organization owner or security manager
with organization Administration write, repository Administration write,
Dependabot alerts read, and Contents read permissions. It refuses duplicate or
out-of-scope attachments, verifies effective repository APIs rather than only
configuration metadata, and exits unsuccessfully when either repository has an
open Dependabot alert. Apply the Terragrunt configuration before this reconciler
so the organization tag ruleset exists.

Rollback only reattaches both repositories to the existing `Public Protection`
code-security configuration after verifying effective secret scanning and push
protection. Release tags stay protected, and future immutable releases remain
immutable.
It preserves the stricter Actions settings:

```bash
bash Stuhlmuller/security-configurations/reconcile-public-control-plane.sh --rollback
```

## Native receipt Actions event policy

GitHub blocks `pull_request_target` in public repositories unless an Actions
policy permits the event. The repository owns one direct `homelab` policy in
`Stuhlmuller/security-configurations/reconcile-homelab-native-receipt-event-policy.sh`.
It permits only `pull_request_target` and `push` for
`.github/workflows/harbor-native-chainguard-receipt-provenance.yml`; every other
workflow and event remains outside this policy.

Both `--check` and `--apply` require a dedicated GitHub App installation token
scoped only to `homelab` with repository Administration write. The list API
requires that permission. The protected workflow creates that token and exposes
it only as `GITHUB_TOKEN` and `GH_TOKEN`; it receives no organization access.

Roll out the policy in this order:

1. Merge this source change to `github-iac/main`. If `homelab` uses a selected
   Actions allowlist, reconcile it from that revision and verify it permits
   `chainguard-actions/actions-checkout@*` before dispatching the policy workflow.
2. Dispatch the protected event-policy workflow with the reviewed current
   `main` SHA and verify it succeeds:

   ```bash
   gh workflow run reconcile-homelab-native-receipt-event-policy.yml \
     --repo Stuhlmuller/github-iac --ref main \
     -f expected_sha=<40-character-main-sha>
   ```
3. Open or synchronize a harmless same-repository `homelab` pull request and
   confirm `Native Chainguard Receipt Provenance` appears and succeeds before
   making that status a required check.

The workflow checks out and rechecks that exact `main` SHA before its single
possible mutation. The reconciler rejects inherited or duplicate policy names,
unexpected sources, broad workflow paths, unexpected events, and concurrent
drift; it also stops when an effective inherited policy cannot be inspected or
can block required receipt execution. It reads the policy back after a create or
update. Do not roll this policy back by deletion:
that can block the required workflow. Make a reviewed source change and
dispatch the reconciler instead.

## Homelab Codex review ruleset

A separate, repository-owned ruleset requires the `Codex Code Review` status
from GitHub Actions on pull requests to homelab's `main`. The separate ruleset
has an empty bypass list, so the existing n8n bypass on the main ruleset cannot
skip review. Homelab publishes the status after validating the Codex GitHub
App's code review for the current PR head.

After verifying the homelab publisher, dispatch the protected
`reconcile-homelab-codex-review-ruleset.yml` workflow at the exact current
`github-iac/main` SHA using its `expected_sha` input. It reads the ruleset back
after applying. To roll back, set the source ruleset enforcement to
`disabled`, merge the change, and dispatch again before retiring the status
publisher.

## Protected deployment

The `Terragrunt Deploy` workflow accepts only the exact 40-character commit SHA currently at `main`.

After the migration script is reviewed and merged, move all 11 public rulesets
to their isolated state addresses once. The script is exact and idempotent;
`--check` must pass before the targeted workflow can plan:

`Stuhlmuller/repositories/public-rulesets.json` is the shared repository and
ruleset-ID inventory used by configuration, migration, and reconciliation.
Wait for every GitHub-IaC plan or deployment to finish, then keep them paused
until migration and `--check` both complete.

```bash
export AWS_PROFILE="<administrator-profile>"
bash Stuhlmuller/repositories/migrate-public-ruleset-state.sh --apply
bash Stuhlmuller/repositories/migrate-public-ruleset-state.sh --check
```

After the migration, run the repository-owned all-public-ruleset reconciler
once with administrator AWS credentials and an administrator GitHub token:

```bash
GITHUB_TOKEN="$(gh auth token)" \
  bash Stuhlmuller/repositories/reconcile-public-rulesets.sh --apply
GITHUB_TOKEN="$(gh auth token)" \
  bash Stuhlmuller/repositories/reconcile-public-rulesets.sh --check
```

The script plans only the 11 declared public-repository rulesets. It rejects
imports, state moves, destructive actions, unrelated drift, or any change
outside removal of the existing integration bypass plus the exact `homelab`
and `github-iac` hardening policies. It applies the verified saved plan and
checks every live ruleset ID afterward. Future `homelab` ruleset changes use
the protected workflow below.

Live verification also requires [GitHub's default additional approval for
unattributed Copilot pull requests](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets#additional-approval-for-unattributed-copilot-pull-requests).
Provider `6.12.1` does not model this public-preview field, so the
repository-owned API check verifies exact default drift directly. GitHub notes
that it has no effect while native required approvals remain zero; `policy-bot`
is the effective approval gate for these repositories.

The workflow never moves state. Dispatch it only after the separate migration:

1. Dispatch `.github/workflows/deploy.yml` on `main` with `expected_sha` set to the reviewed commit.
2. Approve `github-iac-plan`.
3. Review the authenticated, scope-checked plan.
4. Approve `github-iac-production` to apply that exact saved plan.

```bash
gh workflow run deploy.yml --repo Stuhlmuller/github-iac --ref main \
  -f expected_sha=<40-character-main-sha>
```

The workflow targets only the isolated homelab ruleset. It hashes canonical
before and after policy state, binds the before hash to GitHub immediately
before apply, and requires the after hash to contain exactly six checks,
the pull-request and history protections, exact branch conditions, and the
existing n8n bypass actor. Homelab PR branches can merge while behind `main`
when the required checks pass. The
encrypted, versioned saved plan is deleted only after apply and exact live
verification. Rejected, cancelled, or failed runs retain their exact plan
version for investigation and explicit cleanup.

Required GitHub configuration:

- `APP_CLIENT_ID` repository variable for a dedicated deployment App.
- `APP_PRIVATE_KEY` environment secret in both `github-iac-plan` and `github-iac-production`; do not store it as a repository secret.
- The App is installed only on `homelab`, grants repository Administration
  write, and grants no organization or other repository permission. The
  workflow also scopes every generated token to `homelab`.
- Reviewer `rstuhlmuller` on both environments. Administrator bypass is disabled and only the `main` branch can deploy.

Before dispatching the protected workflow, restrict the App installation and
permissions, then rotate its private key into both protected environments:

```bash
set -euo pipefail
private_key_path=/secure/path/github-app-private-key.pem
test -s "$private_key_path"
openssl pkey -check -noout -in "$private_key_path"

for environment in github-iac-plan github-iac-production; do
  gh secret set APP_PRIVATE_KEY --repo Stuhlmuller/github-iac \
    --env "$environment" < "$private_key_path"
  test "$(gh secret list --repo Stuhlmuller/github-iac --env "$environment" \
    --json name --jq 'any(.[]; .name == "APP_PRIVATE_KEY")')" = true
done

repository_has_key="$(gh secret list --repo Stuhlmuller/github-iac \
  --json name --jq 'any(.[]; .name == "APP_PRIVATE_KEY")')"
if [ "$repository_has_key" = true ]; then
  gh secret delete APP_PRIVATE_KEY --repo Stuhlmuller/github-iac
fi
test "$(gh secret list --repo Stuhlmuller/github-iac \
  --json name --jq 'any(.[]; .name == "APP_PRIVATE_KEY")')" = false
```

After this change reaches `main`, adopt the bootstrapped environments into the
declared remote state with administrator AWS and GitHub credentials. Import
only an address that is absent, then review and apply the exact environment-only
plan. This adoption example is scoped to the original Homelab environments.

```bash
set -euo pipefail
export AWS_PROFILE="<administrator-profile>"
export GITHUB_TOKEN="$(gh auth token)"
cd Stuhlmuller/repositories
terragrunt --log-disable init -reconfigure

environment_targets=(
  homelab:homelab-plan
  homelab:homelab-production
)
plan_targets=()
for target in "${environment_targets[@]}"; do
  repository="${target%%:*}"
  environment="${target#*:}"
  address="github_repository_environment.this[\"$repository.$environment\"]"
  if ! terragrunt --log-disable state show "$address" >/dev/null 2>&1; then
    terragrunt --log-disable import "$address" "$target"
  fi
  plan_targets+=("-target=$address")
done

plan_targets+=('-target=github_repository_environment_deployment_policy.this["homelab.homelab-production"]')

environment_plan_dir="$(mktemp -d "${TMPDIR:-/tmp}/github-iac-environments.XXXXXX")"
environment_plan="$environment_plan_dir/plan.out"
environment_plan_json="$environment_plan_dir/plan.json"
trap 'test ! -d "$environment_plan_dir" || rm -rf -- "$environment_plan_dir"' EXIT
terragrunt --log-disable plan -input=false "${plan_targets[@]}" \
  -out="$environment_plan"
terragrunt --log-disable show -json "$environment_plan" > "$environment_plan_json"
expected_environments="$(jq -cn --args '
  $ARGS.positional | map(split(":") | "github_repository_environment.this[\"" + join(".") + "\"]")
' "${environment_targets[@]}")"
jq -e --argjson expected_environments "$expected_environments" '
  [.resource_changes[] | select(.mode == "managed")] as $changes
  | ($changes | map(select(.type == "github_repository_environment"))) as $environments
  | ($changes | map(select(.type == "github_repository_environment_deployment_policy"))) as $branches
  | ($changes | length) == (($expected_environments | length) + 1)
  and ($environments | map(.address) | sort) == ($expected_environments | sort)
  and all($environments[];
    (.change.actions == ["no-op"] or .change.actions == ["update"])
    and .change.before.environment == .change.after.environment
    and ({
      "github-iac-plan": "github-iac",
      "github-iac-production": "github-iac",
      "homelab-plan": "homelab",
      "homelab-production": "homelab"
    }[.change.after.environment] == .change.after.repository)
    and .change.before.repository == .change.after.repository
    and .change.after.can_admins_bypass == false
    and .change.after.prevent_self_review == false
    and (if .change.after.environment == "homelab-plan" or .change.after.environment == "homelab-production" then
      .change.after.reviewers == []
    else
      (.change.after.reviewers | length) == 1
      and (.change.after.reviewers[0].users | sort) == [57728706]
      and .change.after.reviewers[0].teams == []
    end)
    and (if .change.after.environment == "homelab-plan" then
      .change.after.deployment_branch_policy == []
    elif .change.after.environment == "homelab-production" then
      .change.after.deployment_branch_policy == [{
        "custom_branch_policies": true,
        "protected_branches": false
      }]
    else
      .change.after.deployment_branch_policy == [{
        "custom_branch_policies": false,
        "protected_branches": true
      }]
    end)
    and ((.change.importing // null) == null)
    and ((.previous_address // null) == null))
  and ($branches | length) == 1
  and all($branches[];
    .address == "github_repository_environment_deployment_policy.this[\"homelab.homelab-production\"]"
    and (.change.actions == ["create"] or .change.actions == ["no-op"])
    and .change.after.repository == "homelab"
    and .change.after.environment == "homelab-production"
    and .change.after.branch_pattern == "main"
    and .change.after.tag_pattern == null)
' "$environment_plan_json"
terragrunt --log-disable show -no-color "$environment_plan"
printf 'Apply this exact environment-only plan? Type apply: '
read -r environment_confirmation
test "$environment_confirmation" = apply
terragrunt --log-disable apply "$environment_plan"

for target in "${environment_targets[@]}"; do
  repository="${target%%:*}"
  environment="${target#*:}"
  gh api "repos/Stuhlmuller/$repository/environments/$environment" |
    jq -e --arg environment "$environment" '
      .name == $environment
      and .can_admins_bypass == false
      and (if $environment == "homelab-plan" then
        .deployment_branch_policy == null
        and (.protection_rules | length) == 0
      elif $environment == "homelab-production" then
        .deployment_branch_policy == {
          "protected_branches": false,
          "custom_branch_policies": true
        }
        and ([.protection_rules[].type] | sort) == ["branch_policy"]
      else
        .deployment_branch_policy == {
          "protected_branches": true,
          "custom_branch_policies": false
        }
        and ([.protection_rules[].type] | sort) == [
          "branch_policy",
          "required_reviewers"
        ]
      end)
      and ([.protection_rules[] | select(.type == "required_reviewers") | {
        prevent_self_review,
        reviewer_ids: [.reviewers[].reviewer.id]
      }] == (if $environment == "homelab-plan" or $environment == "homelab-production" then [] else [{
        "prevent_self_review": false,
        "reviewer_ids": [57728706]
      }] end))
    '
done
```

Verify the production allowlist has exactly one branch and no tags:

```bash
gh api repos/Stuhlmuller/homelab/environments/homelab-production/deployment-branch-policies |
  jq -e '[.branch_policies[] | {name, type}] == [{"name": "main", "type": "branch"}]'
```

Homelab PR plans start automatically for same-repository branches after the
workflow trust check. Production jobs remain automatic and accept only `main`,
excluding tags. The separate
`github-iac` environments retain reviewer `rstuhlmuller` and disabled
administrator bypass. Their deployment allowlists specify `main`. The ruleset-only deployment
workflow does not reconcile environments. After this change reaches `main`,
dispatch `.github/workflows/homelab-plan-reviewer.yml` on `main` with
`expected_sha` set to its exact current commit. It imports only a missing
`homelab-plan` state address, verifies an approval-only saved plan, and applies
it through the reviewed `github-iac-plan` and `github-iac-production`
environments. A no-change plan exits without an apply. Rollback restores the
homelab plan reviewer in HCL and applies a reviewed saved plan; keep the `main`
allowlist.

Do not dispatch while either environment is absent or while the repository secret remains; GitHub would otherwise auto-create an unprotected environment or expose the fallback repository secret.

### Pipeline environment policies

Apply the repository environment and deployment-policy resources before enabling
jobs that reference a new environment. GitHub otherwise creates a missing
environment with no deployment restrictions.

| Repository | Environment | Allowed branch |
| --- | --- | --- |
| `github-iac` | `github-iac-plan`, `github-iac-production`, `release` | `main` |
| `homelab` | `homelab-production`, `octelium-rscstore-backup`, `homelab-cordium-ci`, `release` | `main` |
| `homelab` | `homelab-cordium-denial` | `codex/cordium-oidc-denial` |
| `renovate` | `renovate-production` | `main` |

Use the environment resource and matching branch-policy resource as the plan
targets for each affected environment. Import an existing environment only if
its address is missing from state. The `homelab-plan` environment continues to
accept PR refs. For the restricted environments, verify the policy reported by
`gh api repos/Stuhlmuller/<repo>/environments/<env>/deployment-branch-policies`
contains exactly the branch in the table and no tag rules.

Do not run an untargeted organization-wide apply to deliver a homelab ruleset change.

## Rollback

Create a forward commit correcting only the incompatible rule while retaining all other protections, the isolated `github_repository_ruleset.existing` state addresses, and the protected workflow. Full code reverts are unsupported because they would require a separate reviewed reverse state migration for all 11 address and ruleset-ID pairs. Never repair live GitHub state manually.

### Homelab Python analysis check migration

Depends on [homelab #2372](https://github.com/Stuhlmuller/homelab/pull/2372)
and its regression coverage in
[homelab #2374](https://github.com/Stuhlmuller/homelab/pull/2374).
The required Python context moves from hosted Code Quality's `Analyze (python)`
to the repository-owned `CodeQL Python` job, still bound to GitHub Actions
(integration `15368`). Hosted Code Quality did not emit the old context on the
observed fork PRs; using its name in another workflow would create duplicate
check names on repository-owned PRs.

The replacement performs real buildless Python analysis with the
`security-and-quality` suite. This preserves security, reliability and
maintainability analysis, without claiming identical hosted Code Quality
coverage. Hosted Code Quality configuration is unchanged.

Land the homelab workflow first and observe a successful `CodeQL Python` run
on its resulting `main` commit. Then use the existing protected saved-plan
workflow for this rules change. Review the plan to ensure the only live change
is the Python context name, preserving its issuing App and every other rule.
The existing declared rules include protections beyond the observed live
ruleset; do not apply an unrelated reconciliation as part of this migration.
Resolve any such drift in a separate reviewed change before applying this plan.
No live rule is changed by opening this PR.

After applying, request fresh pull-request runs for Casey's #2368–#2371 using
the updated base merge tree. Old workflow retries reuse old definitions.
Verify the new required check on each exact head before merging the AgentBox
stack; this change does not perform its credential or cluster deployment.
