provider "cloudflare" {}

data "cloudflare_zone" "lume" {
  filter = {
    name = "canja.pt"
  }
}

locals {
  zone_id    = data.cloudflare_zone.lume.zone_id
  account_id = data.cloudflare_zone.lume.account.id
}

resource "cloudflare_zone_setting" "ssl" {
  zone_id    = local.zone_id
  setting_id = "ssl"
  value      = "strict"
}

resource "cloudflare_zone_setting" "always_use_https" {
  zone_id    = local.zone_id
  setting_id = "always_use_https"
  value      = "on"
}

resource "cloudflare_zone_setting" "min_tls_version" {
  zone_id    = local.zone_id
  setting_id = "min_tls_version"
  value      = "1.2"
}

# Off, with the bot and AI blocking below: they challenge hosted agents, which run no browser.
resource "cloudflare_zone_setting" "browser_check" {
  zone_id    = local.zone_id
  setting_id = "browser_check"
  value      = "off"
}

resource "cloudflare_bot_management" "lume" {
  zone_id                 = local.zone_id
  fight_mode              = false
  ai_bots_protection      = "disabled"
  ai_user                 = "disabled"
  content_bots_protection = "disabled"

  ai_agents = {
    anthropic_agent = "disabled"
    google_agent    = "disabled"
    instinct        = "disabled"
    muse            = "disabled"
    openai_agent    = "disabled"
  }
}

# canja.pt came with its own rate limiting ruleset, and the zone can have only one.
import {
  to = cloudflare_ruleset.rate_limits
  id = "zones/${local.zone_id}/145638e13c96417b92480c4881400bf6"
}

# The Free plan allows one rule, which can't match a host, so it covers the whole zone (docs/README.md, The zone).
resource "cloudflare_ruleset" "rate_limits" {
  zone_id = local.zone_id
  name    = "lume-rate-limits"
  kind    = "zone"
  phase   = "http_ratelimit"

  rules = [{
    ref         = "lume_flood"
    description = "lume-flood"
    expression  = "http.request.uri.path wildcard \"/*\""
    action      = "block"
    ratelimit = {
      characteristics     = ["cf.colo.id", "ip.src"]
      period              = 10
      requests_per_period = 300
      mitigation_timeout  = 10
    }
  }]
}

# Resend's records were added by hand, to verify the domain (docs/README.md, One-time steps).
import {
  to = cloudflare_dns_record.canja_resend_send
  id = "${local.zone_id}/7b485fa3c18a8fdad082a41365e2c58b"
}

import {
  to = cloudflare_dns_record.canja_resend_rsend
  id = "${local.zone_id}/d40622344bf2dcba0a94ead248a1f6bc"
}

import {
  to = cloudflare_dns_record.canja_resend_dkim
  id = "${local.zone_id}/a7765ff3c0b3a91f07c31d56f8a0101f"
}

resource "cloudflare_dns_record" "canja_resend_send" {
  zone_id = local.zone_id
  name    = "send.canja.pt"
  type    = "CNAME"
  content = var.resend_send
  proxied = false
  ttl     = 1
}

resource "cloudflare_dns_record" "canja_resend_rsend" {
  zone_id = local.zone_id
  name    = "rsend.canja.pt"
  type    = "CNAME"
  content = var.resend_rsend
  proxied = false
  ttl     = 1
}

resource "cloudflare_dns_record" "canja_resend_dkim" {
  zone_id = local.zone_id
  name    = "resend._domainkey.canja.pt"
  type    = "TXT"
  content = "\"${var.resend_dkim}\""
  ttl     = 1
}

resource "cloudflare_dns_record" "dmarc" {
  zone_id = local.zone_id
  name    = "_dmarc.canja.pt"
  type    = "TXT"
  content = "\"v=DMARC1; p=none;\""
  ttl     = 1
}

# No name: Cloudflare takes a name as a subdomain to enable, and refuses the apex (code 2007).
resource "cloudflare_email_routing_dns" "lume" {
  zone_id = local.zone_id
}

resource "cloudflare_email_routing_address" "inbox" {
  account_id = local.account_id
  email      = var.alert_email
}

resource "cloudflare_email_routing_rule" "privacidade" {
  zone_id = local.zone_id
  name    = "lume-privacidade"
  enabled = true

  matchers = [{
    type  = "literal"
    field = "to"
    value = "privacidade@canja.pt"
  }]

  actions = [{
    type  = "forward"
    value = [cloudflare_email_routing_address.inbox.email]
  }]

  depends_on = [cloudflare_email_routing_dns.lume]
}

resource "cloudflare_zero_trust_tunnel_cloudflared" "lume" {
  account_id = local.account_id
  name       = "lume-tunnel"
  config_src = "cloudflare"
}

resource "cloudflare_zero_trust_tunnel_cloudflared_config" "lume" {
  account_id = local.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.lume.id

  config = {
    ingress = [
      {
        hostname = "api.canja.pt"
        service  = "http://canja-api.canja.svc.cluster.local:8080"
      },
      {
        hostname = "garrafeira.canja.pt"
        service  = "http://canja-cellar.canja.svc.cluster.local:3000"
      },
      {
        hostname = "argocd.canja.pt"
        service  = "http://argocd-server.argocd.svc.cluster.local:80"
      },
      {
        service = "http_status:404"
      },
    ]
  }
}

data "cloudflare_zero_trust_tunnel_cloudflared_token" "lume" {
  account_id = local.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.lume.id
}

resource "cloudflare_dns_record" "api" {
  zone_id = local.zone_id
  name    = "api.canja.pt"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.lume.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
}

resource "cloudflare_dns_record" "cellar" {
  zone_id = local.zone_id
  name    = "garrafeira.canja.pt"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.lume.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
}

resource "cloudflare_zero_trust_access_identity_provider" "email_code" {
  account_id = local.account_id
  name       = "lume-email-code"
  type       = "onetimepin"
  config     = {}
}

resource "cloudflare_zero_trust_access_policy" "argocd" {
  account_id = local.account_id
  name       = "lume-argocd"
  decision   = "allow"

  include = [{
    email = { email = var.argocd_email }
  }]
}

resource "cloudflare_zero_trust_access_application" "argocd" {
  account_id       = local.account_id
  name             = "lume-argocd"
  type             = "self_hosted"
  domain           = "argocd.canja.pt"
  allowed_idps     = [cloudflare_zero_trust_access_identity_provider.email_code.id]
  session_duration = "24h"

  policies = [{
    id         = cloudflare_zero_trust_access_policy.argocd.id
    precedence = 1
  }]
}

resource "cloudflare_dns_record" "argocd" {
  zone_id = local.zone_id
  name    = "argocd.canja.pt"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.lume.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1

  # The hostname never resolves without Access in front of it.
  depends_on = [cloudflare_zero_trust_access_application.argocd]
}

resource "cloudflare_r2_bucket" "files" {
  account_id   = local.account_id
  name         = "lume-files"
  jurisdiction = "eu"
}

resource "cloudflare_r2_custom_domain" "files" {
  account_id   = local.account_id
  bucket_name  = cloudflare_r2_bucket.canja_files.name
  jurisdiction = cloudflare_r2_bucket.canja_files.jurisdiction
  zone_id      = local.zone_id
  domain       = "files.canja.pt"
  enabled      = true
  min_tls      = "1.2"
}

resource "cloudflare_r2_bucket_cors" "files" {
  account_id   = local.account_id
  bucket_name  = cloudflare_r2_bucket.files.name
  jurisdiction = cloudflare_r2_bucket.files.jurisdiction

  rules = [{
    allowed = {
      origins = [for domain in local.console_domains : "https://${domain}"]
      methods = ["PUT"]
      headers = ["Content-Type"]
    }
    max_age_seconds = 3600
  }]
}

resource "cloudflare_r2_bucket_lifecycle" "files" {
  account_id   = local.account_id
  bucket_name  = cloudflare_r2_bucket.files.name
  jurisdiction = cloudflare_r2_bucket.files.jurisdiction

  rules = [
    {
      id         = "Delete pending uploads"
      enabled    = true
      conditions = { prefix = "pending/" }
      delete_objects_transition = {
        condition = { type = "Age", max_age = 86400 }
      }
    },
    {
      id         = "Default Multipart Abort Rule"
      enabled    = true
      conditions = { prefix = "" }
      abort_multipart_uploads_transition = {
        condition = { type = "Age", max_age = 604800 }
      }
    },
  ]
}

data "cloudflare_account_api_token_permission_groups_list" "r2_write" {
  account_id = local.account_id
  name       = "Workers R2 Storage Bucket Item Write"
}

resource "cloudflare_account_token" "files" {
  account_id = local.account_id
  name       = "lume-files"

  policies = [{
    effect            = "allow"
    permission_groups = [{ id = data.cloudflare_account_api_token_permission_groups_list.r2_write.result[0].id }]
    resources = jsonencode({
      "com.cloudflare.edge.r2.bucket.${local.account_id}_${cloudflare_r2_bucket.files.jurisdiction}_${cloudflare_r2_bucket.files.name}" = "*"
    })
  }]
}

resource "cloudflare_r2_bucket" "canja_files" {
  account_id   = local.account_id
  name         = "canja-files"
  jurisdiction = "eu"
}

resource "cloudflare_r2_bucket_cors" "canja_files" {
  account_id   = local.account_id
  bucket_name  = cloudflare_r2_bucket.canja_files.name
  jurisdiction = cloudflare_r2_bucket.canja_files.jurisdiction

  rules = [{
    allowed = {
      origins = [for domain in local.console_domains : "https://${domain}"]
      methods = ["PUT"]
      headers = ["Content-Type"]
    }
    max_age_seconds = 3600
  }]
}

resource "cloudflare_r2_bucket_lifecycle" "canja_files" {
  account_id   = local.account_id
  bucket_name  = cloudflare_r2_bucket.canja_files.name
  jurisdiction = cloudflare_r2_bucket.canja_files.jurisdiction

  rules = [
    {
      id         = "Delete pending uploads"
      enabled    = true
      conditions = { prefix = "pending/" }
      delete_objects_transition = {
        condition = { type = "Age", max_age = 86400 }
      }
    },
    {
      id         = "Default Multipart Abort Rule"
      enabled    = true
      conditions = { prefix = "" }
      abort_multipart_uploads_transition = {
        condition = { type = "Age", max_age = 604800 }
      }
    },
  ]
}

resource "cloudflare_account_token" "canja_files" {
  account_id = local.account_id
  name       = "canja-files"

  policies = [{
    effect            = "allow"
    permission_groups = [{ id = data.cloudflare_account_api_token_permission_groups_list.r2_write.result[0].id }]
    resources = jsonencode({
      "com.cloudflare.edge.r2.bucket.${local.account_id}_${cloudflare_r2_bucket.canja_files.jurisdiction}_${cloudflare_r2_bucket.canja_files.name}" = "*"
    })
  }]
}

locals {
  # pnpm reads registry tokens from the environment, never from the repo's .npmrc.
  pnpm_auth = {
    type = "secret_text"
    value = jsonencode({
      "https://npm.pkg.github.com" = { "@cantilevr" = { authToken = var.packages_read_token } }
    })
  }

  r2_endpoint = "https://${local.account_id}.${cloudflare_r2_bucket.canja_files.jurisdiction}.r2.cloudflarestorage.com"

  console_env_vars = {
    NODE_VERSION      = { type = "plain_text", value = "26" }
    VITE_API_URL      = { type = "plain_text", value = "https://api.canja.pt" }
    UPLOAD_ORIGIN     = { type = "plain_text", value = local.r2_endpoint }
    FILES_ORIGIN      = { type = "plain_text", value = "https://files.canja.pt" }
    pnpm_config__auth = local.pnpm_auth
  }
}

resource "cloudflare_r2_bucket" "db_backups" {
  account_id   = local.account_id
  name         = "lume-db-backups"
  jurisdiction = "eu"
}

resource "cloudflare_account_token" "db_backups" {
  account_id = local.account_id
  name       = "lume-db-backups"

  policies = [{
    effect            = "allow"
    permission_groups = [{ id = data.cloudflare_account_api_token_permission_groups_list.r2_write.result[0].id }]
    resources = jsonencode({
      "com.cloudflare.edge.r2.bucket.${local.account_id}_${cloudflare_r2_bucket.db_backups.jurisdiction}_${cloudflare_r2_bucket.db_backups.name}" = "*"
    })
  }]
}

resource "cloudflare_r2_bucket" "canja_db_backups" {
  account_id   = local.account_id
  name         = "canja-db-backups"
  jurisdiction = "eu"
}

resource "cloudflare_account_token" "canja_db_backups" {
  account_id = local.account_id
  name       = "canja-db-backups"

  policies = [{
    effect            = "allow"
    permission_groups = [{ id = data.cloudflare_account_api_token_permission_groups_list.r2_write.result[0].id }]
    resources = jsonencode({
      "com.cloudflare.edge.r2.bucket.${local.account_id}_${cloudflare_r2_bucket.canja_db_backups.jurisdiction}_${cloudflare_r2_bucket.canja_db_backups.name}" = "*"
    })
  }]
}

output "r2_endpoint" {
  description = "R2's S3 address, for the API's canja.files.endpoint and Console's UPLOAD_ORIGIN"
  value       = local.r2_endpoint
}

resource "cloudflare_pages_project" "canja_console" {
  account_id        = local.account_id
  name              = "canja-console"
  production_branch = "main"

  source = {
    type = "github"
    config = {
      owner                          = "cantilevr"
      repo_name                      = "canja-console"
      production_branch              = "main"
      production_deployments_enabled = true
      preview_deployment_setting     = "all"
      pr_comments_enabled            = true
    }
  }

  build_config = {
    build_command   = "pnpm run build"
    destination_dir = "dist"
    root_dir        = ""
  }

  deployment_configs = {
    production = {
      build_image_major_version = 3
      env_vars = merge(local.console_env_vars, {
        VITE_SENTRY_DSN         = { type = "plain_text", value = sentry_key.console.dsn["public"] }
        VITE_SENTRY_ENVIRONMENT = { type = "plain_text", value = "production" }
      })
    }
    preview = {
      build_image_major_version = 3
      env_vars = merge(local.console_env_vars, {
        VITE_SENTRY_ENVIRONMENT = { type = "plain_text", value = "preview" }
      })
    }
  }
}

locals {
  console_domains = toset(["console.canja.pt"])
}

resource "cloudflare_pages_domain" "console" {
  for_each     = local.console_domains
  account_id   = local.account_id
  project_name = cloudflare_pages_project.canja_console.name
  name         = each.value
}

resource "cloudflare_dns_record" "console" {
  for_each = local.console_domains
  zone_id  = local.zone_id
  name     = each.value
  type     = "CNAME"
  content  = cloudflare_pages_project.canja_console.subdomain
  proxied  = true
  ttl      = 1
}

resource "cloudflare_pages_project" "canja_site" {
  account_id        = local.account_id
  name              = "canja-site"
  production_branch = "main"

  source = {
    type = "github"
    config = {
      owner                          = "cantilevr"
      repo_name                      = "canja-site"
      production_branch              = "main"
      production_deployments_enabled = true
      preview_deployment_setting     = "all"
      pr_comments_enabled            = true
    }
  }

  build_config = {
    build_command   = "pnpm run build"
    destination_dir = "dist"
    root_dir        = ""
  }

  deployment_configs = {
    production = {
      build_image_major_version = 3
      env_vars                  = local.site_env_vars
    }
    preview = {
      build_image_major_version = 3
      env_vars                  = local.site_env_vars
    }
  }
}

locals {
  site_env_vars = {
    NODE_VERSION      = { type = "plain_text", value = "26" }
    pnpm_config__auth = local.pnpm_auth
  }
}

resource "cloudflare_pages_domain" "site" {
  account_id   = local.account_id
  project_name = cloudflare_pages_project.canja_site.name
  name         = "canja.pt"
}

resource "cloudflare_dns_record" "site" {
  zone_id = local.zone_id
  name    = "canja.pt"
  type    = "CNAME"
  content = cloudflare_pages_project.canja_site.subdomain
  proxied = true
  ttl     = 1
}

# Proxied so the redirect rule below answers it; nothing behind it is ever reached.
resource "cloudflare_dns_record" "www" {
  zone_id = local.zone_id
  name    = "www.canja.pt"
  type    = "CNAME"
  content = "canja.pt"
  proxied = true
  ttl     = 1
}

resource "cloudflare_ruleset" "redirects" {
  zone_id = local.zone_id
  name    = "lume-redirects"
  kind    = "zone"
  phase   = "http_request_dynamic_redirect"

  rules = [{
    ref         = "www_to_apex"
    description = "www.canja.pt to canja.pt, same path and query"
    expression  = "http.host eq \"www.canja.pt\""
    action      = "redirect"
    action_parameters = {
      from_value = {
        status_code           = 301
        preserve_query_string = true
        target_url = {
          expression = "concat(\"https://canja.pt\", http.request.uri.path)"
        }
      }
    }
  }]
}

resource "cloudflare_ruleset" "cache" {
  zone_id = local.zone_id
  name    = "lume-cache"
  kind    = "zone"
  phase   = "http_request_cache_settings"

  rules = [{
    ref         = "cellar_resized_photos"
    description = "lume-cellar's resized photos, fresh for 30 days; errors never kept"
    expression  = "http.host eq \"garrafeira.canja.pt\" and http.request.uri.path eq \"/_next/image\""
    action      = "set_cache_settings"
    action_parameters = {
      cache = true
      edge_ttl = {
        mode    = "override_origin"
        default = 2592000
        status_code_ttl = [{
          status_code_range = { from = 400, to = 599 }
          value             = -1
        }]
      }
    }
  }]
}
