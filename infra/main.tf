provider "azurerm" {
  features {}
  subscription_id                 = var.subscription_id
  resource_provider_registrations = "none"
}

data "azurerm_resource_group" "this" {
  name = var.resource_group_name
}

resource "azurerm_kubernetes_cluster" "this" {
  name                = var.aks_cluster_name
  location            = data.azurerm_resource_group.this.location
  resource_group_name = data.azurerm_resource_group.this.name
  dns_prefix          = var.aks_cluster_name
  sku_tier            = "Free"
  tags                = var.tags

  default_node_pool {
    name            = "default"
    node_count      = var.aks_node_count
    vm_size         = var.aks_vm_size
    os_disk_size_gb = 30
  }

  identity {
    type = "SystemAssigned"
  }
}

provider "kubernetes" {
  host                   = azurerm_kubernetes_cluster.this.kube_config[0].host
  client_certificate     = base64decode(azurerm_kubernetes_cluster.this.kube_config[0].client_certificate)
  client_key             = base64decode(azurerm_kubernetes_cluster.this.kube_config[0].client_key)
  cluster_ca_certificate = base64decode(azurerm_kubernetes_cluster.this.kube_config[0].cluster_ca_certificate)
}

resource "random_password" "litellm_master_key" {
  count   = var.litellm_master_key == null ? 1 : 0
  length  = 32
  special = false
}

resource "random_password" "litellm_salt_key" {
  count   = var.litellm_salt_key == null ? 1 : 0
  length  = 32
  special = false
}

resource "random_password" "postgres_password" {
  count   = var.postgres_password == null ? 1 : 0
  length  = 24
  special = false
}

locals {
  master_key  = coalesce(var.litellm_master_key, try("sk-${random_password.litellm_master_key[0].result}", ""))
  salt_key    = coalesce(var.litellm_salt_key, try("sk-salt-${random_password.litellm_salt_key[0].result}", ""))
  pg_password = coalesce(var.postgres_password, try(random_password.postgres_password[0].result, ""))
}

resource "kubernetes_namespace_v1" "litellm" {
  metadata {
    name = var.litellm_namespace
  }
}

resource "kubernetes_secret_v1" "litellm" {
  metadata {
    name      = "litellm-secrets"
    namespace = kubernetes_namespace_v1.litellm.metadata[0].name
  }

  data = {
    LITELLM_MASTER_KEY = local.master_key
    LITELLM_SALT_KEY   = local.salt_key
    POSTGRES_PASSWORD  = local.pg_password
    DATABASE_URL       = "postgresql://litellm:${local.pg_password}@litellm-postgres:5432/litellm"
  }
}

resource "kubernetes_config_map_v1" "litellm_config" {
  metadata {
    name      = "litellm-config"
    namespace = kubernetes_namespace_v1.litellm.metadata[0].name
  }

  data = {
    "config.yaml" = <<-EOT
      general_settings:
        store_model_in_db: true
    EOT
  }
}

resource "kubernetes_persistent_volume_claim_v1" "postgres" {
  wait_until_bound = false

  metadata {
    name      = "litellm-postgres-pvc"
    namespace = kubernetes_namespace_v1.litellm.metadata[0].name
  }

  spec {
    access_modes = ["ReadWriteOnce"]
    resources {
      requests = {
        storage = "5Gi"
      }
    }
  }
}

resource "kubernetes_deployment_v1" "postgres" {
  metadata {
    name      = "litellm-postgres"
    namespace = kubernetes_namespace_v1.litellm.metadata[0].name
    labels = {
      app = "litellm-postgres"
    }
  }

  spec {
    replicas = 1

    selector {
      match_labels = {
        app = "litellm-postgres"
      }
    }

    template {
      metadata {
        labels = {
          app = "litellm-postgres"
        }
      }

      spec {
        container {
          name  = "postgres"
          image = "postgres:16-alpine"

          port {
            container_port = 5432
          }

          env {
            name  = "POSTGRES_USER"
            value = "litellm"
          }

          env {
            name  = "POSTGRES_DB"
            value = "litellm"
          }

          env {
            name = "POSTGRES_PASSWORD"
            value_from {
              secret_key_ref {
                name = kubernetes_secret_v1.litellm.metadata[0].name
                key  = "POSTGRES_PASSWORD"
              }
            }
          }

          env {
            name  = "PGDATA"
            value = "/var/lib/postgresql/data/pgdata"
          }

          volume_mount {
            name       = "pgdata"
            mount_path = "/var/lib/postgresql/data"
          }
        }

        volume {
          name = "pgdata"
          persistent_volume_claim {
            claim_name = kubernetes_persistent_volume_claim_v1.postgres.metadata[0].name
          }
        }
      }
    }
  }
}

resource "kubernetes_service_v1" "postgres" {
  metadata {
    name      = "litellm-postgres"
    namespace = kubernetes_namespace_v1.litellm.metadata[0].name
  }

  spec {
    selector = {
      app = "litellm-postgres"
    }

    port {
      port        = 5432
      target_port = 5432
    }
  }
}

resource "kubernetes_deployment_v1" "litellm" {
  metadata {
    name      = "litellm-proxy"
    namespace = kubernetes_namespace_v1.litellm.metadata[0].name
    labels = {
      app = "litellm-proxy"
    }
  }

  spec {
    replicas = 1

    selector {
      match_labels = {
        app = "litellm-proxy"
      }
    }

    template {
      metadata {
        labels = {
          app = "litellm-proxy"
        }
      }

      spec {
        container {
          name  = "litellm"
          image = var.litellm_image
          args  = ["--config", "/app/config.yaml", "--port", "4000"]

          port {
            container_port = 4000
          }

          env {
            name  = "STORE_MODEL_IN_DB"
            value = "True"
          }

          env {
            name = "DATABASE_URL"
            value_from {
              secret_key_ref {
                name = kubernetes_secret_v1.litellm.metadata[0].name
                key  = "DATABASE_URL"
              }
            }
          }

          env {
            name = "LITELLM_MASTER_KEY"
            value_from {
              secret_key_ref {
                name = kubernetes_secret_v1.litellm.metadata[0].name
                key  = "LITELLM_MASTER_KEY"
              }
            }
          }

          env {
            name = "LITELLM_SALT_KEY"
            value_from {
              secret_key_ref {
                name = kubernetes_secret_v1.litellm.metadata[0].name
                key  = "LITELLM_SALT_KEY"
              }
            }
          }

          volume_mount {
            name       = "config"
            mount_path = "/app/config.yaml"
            sub_path   = "config.yaml"
            read_only  = true
          }

          readiness_probe {
            tcp_socket {
              port = 4000
            }
            initial_delay_seconds = 15
            period_seconds        = 10
          }
        }

        volume {
          name = "config"
          config_map {
            name = kubernetes_config_map_v1.litellm_config.metadata[0].name
          }
        }
      }
    }
  }

  depends_on = [
    kubernetes_deployment_v1.postgres,
    kubernetes_service_v1.postgres,
  ]
}

resource "kubernetes_service_v1" "litellm" {
  metadata {
    name      = "litellm-proxy"
    namespace = kubernetes_namespace_v1.litellm.metadata[0].name
  }

  spec {
    type = "LoadBalancer"

    selector = {
      app = "litellm-proxy"
    }

    port {
      port        = 4000
      target_port = 4000
    }
  }
}
