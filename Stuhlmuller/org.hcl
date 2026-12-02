locals {
  organization = "Stuhlmuller"
  default_repository_config = {
    has_issues                 = true
    allow_auto_merge           = true
    allow_rebase_merge         = false
    allow_squash_merge         = true
    allow_update_branch        = true
    visibility                 = "private"
    gitignore_template         = null
    default_branch             = "main"
    require_code_owner_reviews = false
    is_template                = false
    ruleset                    = [{ name = "main" }]
    delete_branch_on_merge     = true
  }
  default_repository_ruleset_config = {
    name                       = ""
    target                     = "branch"
    enforcement                = "active"
    require_code_owner_reviews = true
    require_signed_commits     = false
    conditions                 = [{ include = ["~DEFAULT_BRANCH"], exclude = [] }]
    creation                   = true
    update                     = false
    deletion                   = true
    required_status_checks = [
      {
        required_check = [
          {
            context        = "policy-bot: main"
            integration_id = 3280987
          }
        ]
      }
    ]
    bypass_actors = [
      {
        actor_id    = 5015161 # n8n - rstuhlmuller
        actor_type  = "Integration"
        bypass_mode = "pull_request"
      }
    ]
  }
  organization_rulesets = [
    {
      name        = "public-release-tags"
      target      = "tag"
      enforcement = "active"
      conditions = [
        {
          repository_name = {
            include = ["github-iac", "homelab"]
            exclude = []
          }
          ref_name = {
            include = ["~ALL"]
            exclude = []
          }
        }
      ]
      update   = true
      deletion = true
      bypass_actors = [
        {
          actor_id    = 5015161 # n8n - rstuhlmuller
          actor_type  = "Integration"
          bypass_mode = "always"
        }
      ]
    }
  ]
}
