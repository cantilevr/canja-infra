provider "grafana" {}

locals {
  grafana_stack = "vividcow650"
}

data "grafana_cloud_stack" "canja" {
  slug = local.grafana_stack
}

resource "grafana_cloud_access_policy" "canja_alloy" {
  region       = data.grafana_cloud_stack.canja.region_slug
  name         = "canja-alloy"
  display_name = "canja-alloy"
  scopes       = ["metrics:write", "logs:write", "traces:write"]

  realm {
    type       = "stack"
    identifier = data.grafana_cloud_stack.canja.id
  }
}

resource "grafana_cloud_access_policy_token" "canja_alloy" {
  region           = data.grafana_cloud_stack.canja.region_slug
  access_policy_id = grafana_cloud_access_policy.canja_alloy.policy_id
  name             = "canja-alloy"
  display_name     = "canja-alloy"
}

resource "grafana_cloud_stack_service_account" "canja_terraform" {
  stack_slug = data.grafana_cloud_stack.canja.slug
  name       = "canja-terraform"
  role       = "Admin"
}

resource "grafana_cloud_stack_service_account_token" "canja_terraform" {
  stack_slug         = data.grafana_cloud_stack.canja.slug
  service_account_id = grafana_cloud_stack_service_account.canja_terraform.id
  name               = "canja-terraform"
}

resource "grafana_cloud_access_policy" "canja_synthetic_monitoring" {
  region       = data.grafana_cloud_stack.canja.region_slug
  name         = "canja-synthetic-monitoring"
  display_name = "canja-synthetic-monitoring"
  scopes       = ["metrics:write", "logs:write", "traces:write", "stacks:read"]

  realm {
    type       = "stack"
    identifier = data.grafana_cloud_stack.canja.id
  }
}

resource "grafana_cloud_access_policy_token" "canja_synthetic_monitoring" {
  region           = data.grafana_cloud_stack.canja.region_slug
  access_policy_id = grafana_cloud_access_policy.canja_synthetic_monitoring.policy_id
  name             = "canja-synthetic-monitoring"
  display_name     = "canja-synthetic-monitoring"
}

resource "grafana_synthetic_monitoring_installation" "canja" {
  stack_id              = data.grafana_cloud_stack.canja.id
  metrics_publisher_key = grafana_cloud_access_policy_token.canja_synthetic_monitoring.token
}

# Grafana can't rename these. The canja ones above take over; these go in a second landing.
resource "grafana_cloud_access_policy" "alloy" {
  region       = data.grafana_cloud_stack.canja.region_slug
  name         = "lume-alloy"
  display_name = "lume-alloy"
  scopes       = ["metrics:write", "logs:write", "traces:write"]

  realm {
    type       = "stack"
    identifier = data.grafana_cloud_stack.canja.id
  }
}

resource "grafana_cloud_access_policy_token" "alloy" {
  region           = data.grafana_cloud_stack.canja.region_slug
  access_policy_id = grafana_cloud_access_policy.alloy.policy_id
  name             = "lume-alloy"
  display_name     = "lume-alloy"
}

resource "grafana_cloud_stack_service_account" "terraform" {
  stack_slug = data.grafana_cloud_stack.canja.slug
  name       = "lume-terraform"
  role       = "Admin"
}

resource "grafana_cloud_stack_service_account_token" "terraform" {
  stack_slug         = data.grafana_cloud_stack.canja.slug
  service_account_id = grafana_cloud_stack_service_account.terraform.id
  name               = "lume-terraform"
}

resource "grafana_cloud_access_policy" "synthetic_monitoring" {
  region       = data.grafana_cloud_stack.canja.region_slug
  name         = "lume-synthetic-monitoring"
  display_name = "lume-synthetic-monitoring"
  scopes       = ["metrics:write", "logs:write", "traces:write", "stacks:read"]

  realm {
    type       = "stack"
    identifier = data.grafana_cloud_stack.canja.id
  }
}

resource "grafana_cloud_access_policy_token" "synthetic_monitoring" {
  region           = data.grafana_cloud_stack.canja.region_slug
  access_policy_id = grafana_cloud_access_policy.synthetic_monitoring.policy_id
  name             = "lume-synthetic-monitoring"
  display_name     = "lume-synthetic-monitoring"
}

resource "grafana_synthetic_monitoring_installation" "lume" {
  stack_id              = data.grafana_cloud_stack.canja.id
  metrics_publisher_key = grafana_cloud_access_policy_token.synthetic_monitoring.token
}

provider "grafana" {
  alias           = "stack"
  url             = data.grafana_cloud_stack.canja.url
  auth            = grafana_cloud_stack_service_account_token.terraform.key
  stack_id        = tonumber(data.grafana_cloud_stack.canja.id)
  sm_url          = grafana_synthetic_monitoring_installation.lume.stack_sm_api_url
  sm_access_token = grafana_synthetic_monitoring_installation.lume.sm_access_token
}

locals {
  probes = {
    frankfurt = 22
    london    = 21
  }
  irm_user        = "U33DV7P8XPVA8"
  prometheus      = "grafanacloud-prom"
  usage           = "grafanacloud-usage"
  failed_runs     = "canja_job_run_seconds_count{outcome=\"failed\"}"
  root_filesystem = "mountpoint=\"/\", fstype!~\"tmpfs|overlay\""
  free_tier_used  = "max(last_over_time(grafanacloud_org_%s[7d])) / max(last_over_time(grafanacloud_org_%s[7d]))"
  uptime_checks = {
    "API" = {
      job    = "canja-api-health"
      target = "https://api.canja.pt/health"
    }
    "canja-cellar" = {
      job    = "canja-cellar-health"
      target = "https://garrafeira.canja.pt/health"
    }
  }
  urgent_rules = merge({
    for name, check in local.uptime_checks : "${name} unreachable" => {
      expr      = "count(max by (probe) (probe_success{job=\"${check.job}\"}) < 1)"
      op        = "gt"
      threshold = 1
      for       = "0s"
      summary   = "${trimprefix(check.target, "https://")} fails from both Frankfurt and London"
    }
    }, {
    "API keeps restarting" = {
      expr      = "max(increase(kube_pod_container_status_restarts_total{namespace=\"canja\", container=\"canja-api\"}[15m]))"
      op        = "gt"
      threshold = 2.5
      for       = "0s"
      summary   = "The API's pod restarted 3 times or more in 15 minutes"
    }
    "Node out of memory" = {
      expr      = "max(1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)"
      op        = "gt"
      threshold = 0.9
      for       = "10m"
      summary   = "The node's memory has been above 90% for 10 minutes"
    }
    "Node out of disk" = {
      expr      = "max(1 - node_filesystem_avail_bytes{${local.root_filesystem}} / node_filesystem_size_bytes{${local.root_filesystem}})"
      op        = "gt"
      threshold = 0.9
      for       = "0s"
      summary   = "The node's disk is above 90%"
    }
  })
  email_rules = {
    "canja-cellar keeps restarting" = {
      expr      = "max(increase(kube_pod_container_status_restarts_total{namespace=\"canja\", container=\"canja-cellar\"}[15m]))"
      op        = "gt"
      threshold = 2.5
      for       = "0s"
      summary   = "canja-cellar's pod restarted 3 times or more in 15 minutes"
    }
    "Errors rising" = {
      expr      = "sum(rate(http_server_requests_seconds_count{namespace=\"canja\", status=~\"5..\"}[5m])) / sum(rate(http_server_requests_seconds_count{namespace=\"canja\"}[5m]))"
      op        = "gt"
      threshold = 0.01
      for       = "15m"
      summary   = "More than 1% of the API's requests have answered 5xx for 15 minutes"
    }
    "An event can't be delivered" = {
      expr      = "max by (listener) (canja_event_stuck)"
      op        = "gt"
      threshold = 0
      for       = "0s"
      summary   = "An event's delivery to {{ $labels.listener }} has failed 10 times"
    }
    "A job failed" = {
      expr      = "sum by (job) ((${local.failed_runs} unless ${local.failed_runs} offset 10m) or increase(${local.failed_runs}[10m]))"
      op        = "gt"
      threshold = 0
      for       = "0s"
      summary   = "The job {{ $labels.job }} ended in an error"
    }
    "A job stopped running" = {
      expr      = "min by (job) (timestamp(canja_job_last_success_seconds) - canja_job_last_success_seconds) - 2 * max by (job) (canja_job_interval_seconds)"
      op        = "gt"
      threshold = 0
      for       = "0s"
      summary   = "The job {{ $labels.job }} hasn't succeeded in twice its interval"
    }
    "Database getting full" = {
      expr      = "max(1 - node_filesystem_avail_bytes{${local.root_filesystem}} / node_filesystem_size_bytes{${local.root_filesystem}})"
      op        = "gt"
      threshold = 0.8
      for       = "0s"
      summary   = "The node's disk, which holds the database, is above 80%"
    }
    "Database busy" = {
      expr      = "sum(rate(container_cpu_usage_seconds_total{namespace=\"canja\", container=\"postgres\"}[5m])) / count(node_cpu_seconds_total{mode=\"idle\"})"
      op        = "gt"
      threshold = 0.8
      for       = "30m"
      summary   = "Postgres has used more than 80% of the node's CPUs for 30 minutes"
    }
    "A free tier running out" = {
      source = local.usage
      expr = join(" or ", [
        for tier, series in {
          metrics = ["metrics_billable_series", "metrics_included_series"]
          logs    = ["logs_usage", "logs_included_usage"]
          traces  = ["traces_usage", "traces_included_usage"]
        } : "label_replace(${format(local.free_tier_used, series[0], series[1])}, \"tier\", \"${tier}\", \"\", \"\")"
      ])
      op        = "gt"
      threshold = 0.8
      for       = "0s"
      summary   = "Grafana Cloud's {{ $labels.tier }} use has passed 80% of the free tier"
    }
    "Telemetry stopped" = {
      expr      = "absent_over_time(node_memory_MemTotal_bytes[10m])"
      op        = "gt"
      threshold = 0
      for       = "0s"
      summary   = "No node metrics have reached Grafana for 10 minutes: Alloy may have stopped"
    }
  }
  rule_groups = {
    for level, rules in { urgent = local.urgent_rules, email = local.email_rules } : level => {
      for name, rule in rules : name => merge({ source = local.prometheus }, rule)
    }
  }
}

resource "grafana_synthetic_monitoring_check" "health" {
  for_each  = local.uptime_checks
  provider  = grafana.stack
  job       = each.value.job
  target    = each.value.target
  enabled   = true
  frequency = 240000
  timeout   = 10000
  probes    = values(local.probes)

  settings {
    http {
      method          = "GET"
      fail_if_not_ssl = true
    }
  }
}

moved {
  from = grafana_synthetic_monitoring_check.api_health
  to   = grafana_synthetic_monitoring_check.health["API"]
}

moved {
  from = grafana_synthetic_monitoring_check.health["lume-cellar"]
  to   = grafana_synthetic_monitoring_check.health["canja-cellar"]
}

resource "grafana_oncall_escalation_chain" "urgent" {
  provider = grafana.stack
  name     = "canja-urgent"
}

resource "grafana_oncall_escalation" "notify_you" {
  provider            = grafana.stack
  escalation_chain_id = grafana_oncall_escalation_chain.urgent.id
  type                = "notify_persons"
  persons_to_notify   = [local.irm_user]
  important           = true
  position            = 0
}

resource "grafana_oncall_integration" "canja_urgent" {
  provider = grafana.stack
  name     = "canja-urgent"
  type     = "grafana_alerting"

  default_route {
    escalation_chain_id = grafana_oncall_escalation_chain.urgent.id
  }
}

resource "grafana_apps_notifications_receiver_v1beta1" "canja_email" {
  provider = grafana.stack

  metadata {
    uid = "canja-email"
  }

  spec {
    title = "canja-email"

    email_v1 {
      uid       = "canja-email"
      addresses = [var.alert_email]
    }
  }
}

resource "grafana_apps_notifications_receiver_v1beta1" "canja_urgent" {
  provider = grafana.stack

  metadata {
    uid = "canja-urgent"
  }

  spec {
    title = "canja-urgent"

    oncall_v1 {
      uid = "canja-urgent"
      # Whoever has the link can page, and plans are public.
      url = sensitive(grafana_oncall_integration.canja_urgent.link)
    }
  }
}

# A contact point's uid can't change, and the integration's link was in public plans: these go in the second landing too.
resource "grafana_oncall_integration" "urgent" {
  provider = grafana.stack
  name     = "lume-urgent"
  type     = "grafana_alerting"

  default_route {
    escalation_chain_id = grafana_oncall_escalation_chain.urgent.id
  }
}

resource "grafana_apps_notifications_receiver_v1beta1" "email" {
  provider = grafana.stack

  metadata {
    uid = "lume-email"
  }

  spec {
    title = "lume-email"

    email_v1 {
      uid       = "lume-email"
      addresses = [var.alert_email]
    }
  }
}

resource "grafana_apps_notifications_receiver_v1beta1" "urgent" {
  provider = grafana.stack

  metadata {
    uid = "lume-urgent"
  }

  spec {
    title = "lume-urgent"

    oncall_v1 {
      uid = "lume-urgent"
      url = grafana_oncall_integration.urgent.link
    }
  }
}

resource "grafana_notification_policy" "canja" {
  provider      = grafana.stack
  contact_point = grafana_apps_notifications_receiver_v1beta1.canja_email.spec.title
  group_by      = ["alertname"]

  policy {
    contact_point = grafana_apps_notifications_receiver_v1beta1.canja_urgent.spec.title
    continue      = true

    matcher {
      label = "level"
      match = "="
      value = "urgent"
    }
  }

  policy {
    contact_point = grafana_apps_notifications_receiver_v1beta1.canja_email.spec.title

    matcher {
      label = "level"
      match = "=~"
      value = ".+"
    }
  }
}

resource "grafana_folder" "canja" {
  provider = grafana.stack
  title    = "canja-alerts"
}

resource "grafana_rule_group" "canja" {
  for_each         = local.rule_groups
  provider         = grafana.stack
  name             = "canja-${each.key}"
  folder_uid       = grafana_folder.canja.uid
  interval_seconds = 60

  dynamic "rule" {
    for_each = each.value

    content {
      name           = rule.key
      condition      = "B"
      for            = rule.value.for
      no_data_state  = "OK"
      exec_err_state = "Error"
      labels         = { level = each.key }
      annotations    = { summary = rule.value.summary }

      data {
        ref_id         = "A"
        datasource_uid = rule.value.source

        relative_time_range {
          from = 600
          to   = 0
        }

        model = jsonencode({
          refId   = "A"
          expr    = rule.value.expr
          instant = true
        })
      }

      data {
        ref_id         = "B"
        datasource_uid = "__expr__"

        relative_time_range {
          from = 0
          to   = 0
        }

        model = jsonencode({
          refId      = "B"
          type       = "threshold"
          expression = "A"
          conditions = [{
            evaluator = { type = rule.value.op, params = [rule.value.threshold] }
          }]
        })
      }
    }
  }
}

moved {
  from = grafana_notification_policy.lume
  to   = grafana_notification_policy.canja
}

moved {
  from = grafana_folder.lume
  to   = grafana_folder.canja
}

moved {
  from = grafana_rule_group.lume
  to   = grafana_rule_group.canja
}
