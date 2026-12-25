locals {
  public_subnets = {
    ru-central1-a = "192.168.10.0/24"
    ru-central1-b = "192.168.11.0/24"
    ru-central1-d = "192.168.12.0/24"
    ru-central1-e = "192.168.13.0/24"
  }
}

resource "yandex_vpc_network" "diploma" {
  name = "diploma-vpc"
}

resource "yandex_vpc_subnet" "public" {
  for_each = local.public_subnets

  name           = "diploma-public-${each.key}"
  zone           = each.key
  network_id     = yandex_vpc_network.diploma.id
  v4_cidr_blocks = [each.value]
}

output "network_id" {
  value = yandex_vpc_network.diploma.id
}

output "public_subnets" {
  value = {
    for zone, subnet in yandex_vpc_subnet.public : zone => {
      id   = subnet.id
      cidr = subnet.v4_cidr_blocks[0]
    }
  }
}
