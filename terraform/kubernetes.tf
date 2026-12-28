provider "kubernetes" {
  host                   = "https://${hcloud_server.lume.ipv4_address}:6443"
  cluster_ca_certificate = tls_self_signed_cert.k3s_ca["server-ca"].cert_pem
  client_certificate     = tls_locally_signed_cert.k3s_admin.cert_pem
  client_key             = tls_private_key.k3s_admin.private_key_pem
}

resource "random_password" "db_owner" {
  length  = 32
  special = false
}

resource "random_password" "db_app" {
  length  = 32
  special = false
}

locals {
  db_owner = "lume_owner"
  db_app   = "lume_app"
}

# lume-server's cluster keeps these: Terraform only stops managing them, since it can't reach them once
# that server is off.
removed {
  from = kubernetes_namespace_v1.lume

  lifecycle {
    destroy = false
  }
}

removed {
  from = kubernetes_namespace_v1.monitoring

  lifecycle {
    destroy = false
  }
}

removed {
  from = kubernetes_namespace_v1.cloudflared

  lifecycle {
    destroy = false
  }
}

removed {
  from = kubernetes_secret_v1.cloudflared_token

  lifecycle {
    destroy = false
  }
}

removed {
  from = kubernetes_secret_v1.grafana_cloud

  lifecycle {
    destroy = false
  }
}

removed {
  from = kubernetes_secret_v1.db_owner

  lifecycle {
    destroy = false
  }
}

removed {
  from = kubernetes_secret_v1.db_app

  lifecycle {
    destroy = false
  }
}

removed {
  from = kubernetes_secret_v1.db_backups

  lifecycle {
    destroy = false
  }
}

removed {
  from = kubernetes_secret_v1.lume_api

  lifecycle {
    destroy = false
  }
}

removed {
  from = kubernetes_secret_v1.lume_cellar

  lifecycle {
    destroy = false
  }
}
