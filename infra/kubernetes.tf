variable "admin_cidr" {
  type        = string
  description = "Публичный IPv4 машины с kubectl в формате x.x.x.x/32."

  validation {
    condition     = can(cidrnetmask(var.admin_cidr)) && endswith(var.admin_cidr, "/32") && var.admin_cidr != "0.0.0.0/32"
    error_message = "Укажите адрес администратора в формате IPv4/32."
  }
}

variable "kubernetes_cluster_service_account_id" {
  type = string
}

variable "kubernetes_node_service_account_id" {
  type = string
}

locals {
  master_zone   = "ru-central1-a"
  pod_cidr      = "10.96.0.0/16"
  services_cidr = "10.112.0.0/16"
}

resource "yandex_vpc_security_group" "kubernetes" {
  name       = "diploma-k8s-internal"
  network_id = yandex_vpc_network.diploma.id

  ingress {
    description       = "Yandex Network Load Balancer health checks"
    protocol          = "TCP"
    from_port         = 0
    to_port           = 65535
    predefined_target = "loadbalancer_healthchecks"
  }

  ingress {
    description    = "Diploma app HTTP NodePort"
    protocol       = "TCP"
    port           = 30080
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description    = "Grafana HTTP NodePort"
    protocol       = "TCP"
    port           = 30081
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description       = "Master and nodes"
    protocol          = "ANY"
    predefined_target = "self_security_group"
  }

  ingress {
    description    = "Pods and services"
    protocol       = "ANY"
    v4_cidr_blocks = [local.pod_cidr, local.services_cidr]
  }

  ingress {
    description    = "Node health checks"
    protocol       = "ICMP"
    v4_cidr_blocks = ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"]
  }

  egress {
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "yandex_vpc_security_group" "kubernetes_api" {
  name       = "diploma-k8s-api"
  network_id = yandex_vpc_network.diploma.id

  ingress {
    protocol          = "TCP"
    port              = 443
    security_group_id = yandex_vpc_security_group.bastion.id
  }

  dynamic "ingress" {
    for_each = toset(["443", "6443"])

    content {
      protocol       = "TCP"
      port           = tonumber(ingress.value)
      v4_cidr_blocks = [var.admin_cidr]
    }
  }
}

resource "yandex_kubernetes_cluster" "diploma" {
  name                    = "diploma-k8s"
  network_id              = yandex_vpc_network.diploma.id
  service_account_id      = var.kubernetes_cluster_service_account_id
  node_service_account_id = var.kubernetes_node_service_account_id
  release_channel         = "STABLE"
  cluster_ipv4_ranges     = [local.pod_cidr]
  service_ipv4_range      = local.services_cidr

  master {
    public_ip         = true
    etcd_cluster_size = 1
    security_group_ids = [
      yandex_vpc_security_group.kubernetes.id,
      yandex_vpc_security_group.kubernetes_api.id,
    ]

    master_location {
      zone      = local.master_zone
      subnet_id = yandex_vpc_subnet.public[local.master_zone].id
    }
  }
}

resource "yandex_kubernetes_node_group" "workers" {
  # Existing subnet in ru-central1-b remains managed, but cannot host new nodes.
  for_each = {
    for zone, subnet in yandex_vpc_subnet.public : zone => subnet
    if zone != "ru-central1-b"
  }
  name       = "diploma-workers-${each.key}"
  cluster_id = yandex_kubernetes_cluster.diploma.id

  instance_template {
    platform_id = "standard-v3"

    resources {
      cores         = 2
      core_fraction = 50
      memory        = 4
    }

    scheduling_policy {
      preemptible = true
    }

    boot_disk {
      type = "network-ssd"
      size = 64
    }

    container_runtime {
      type = "containerd"
    }

    network_interface {
      subnet_ids         = [each.value.id]
      security_group_ids = [yandex_vpc_security_group.kubernetes.id]
      nat                = true
    }
  }

  allocation_policy {
    location {
      zone = each.key
    }
  }

  scale_policy {
    fixed_scale {
      size = 1
    }
  }

  deploy_policy {
    max_expansion   = 0
    max_unavailable = 1
  }
}

output "kubernetes_cluster_id" {
  value = yandex_kubernetes_cluster.diploma.id
}

output "kubernetes_external_endpoint" {
  value = yandex_kubernetes_cluster.diploma.master[0].external_v4_endpoint
}

output "kubernetes_node_group_ids" {
  value = { for zone, group in yandex_kubernetes_node_group.workers : zone => group.id }
}
