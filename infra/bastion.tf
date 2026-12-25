data "yandex_compute_image" "bastion" {
  family = "ubuntu-2404-lts"
}

resource "yandex_vpc_security_group" "bastion" {
  name       = "diploma-bastion"
  network_id = yandex_vpc_network.diploma.id

  ingress {
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    protocol       = "TCP"
    port           = 443
    v4_cidr_blocks = [local.public_subnets[local.master_zone]]
  }
}

resource "yandex_compute_instance" "bastion" {
  name        = "diploma-bastion"
  zone        = local.master_zone
  platform_id = "standard-v3"
  resources {
    cores         = 2
    memory        = 2
    core_fraction = 20
  }
  scheduling_policy {
    preemptible = true
  }
  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.bastion.id
      type     = "network-hdd"
      size     = 20
    }
  }
  network_interface {
    subnet_id          = yandex_vpc_subnet.public[local.master_zone].id
    nat                = true
    security_group_ids = [yandex_vpc_security_group.bastion.id]
  }
  metadata = {
    ssh-keys = "ubuntu:${trimspace(file(pathexpand("~/.ssh/diploma_bastion.pub")))}"
  }
}

output "bastion_ip" {
  value = yandex_compute_instance.bastion.network_interface[0].nat_ip_address
}
