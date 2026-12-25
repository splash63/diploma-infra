terraform {
  required_version = ">= 1.11, < 2.0"

  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = "0.253.0"
    }
  }
}

provider "yandex" {
  folder_id = var.folder_id
}

variable "folder_id" {
  type        = string
  description = "ID каталога, выделенного для дипломного стенда."
}

resource "yandex_iam_service_account" "terraform" {
  folder_id   = var.folder_id
  name        = "diploma-terraform"
  description = "Управление инфраструктурой дипломного стенда"
}

resource "yandex_resourcemanager_folder_iam_member" "network" {
  folder_id = var.folder_id
  role      = "vpc.privateAdmin"
  member    = "serviceAccount:${yandex_iam_service_account.terraform.id}"
}

resource "yandex_storage_bucket" "terraform_state" {
  folder_id     = var.folder_id
  bucket_prefix = "diploma-tfstate-"
  force_destroy = false

  anonymous_access_flags {
    read        = false
    list        = false
    config_read = false
  }

  versioning {
    enabled = true
  }
}

resource "yandex_storage_bucket_iam_binding" "terraform_state" {
  bucket = yandex_storage_bucket.terraform_state.bucket
  role   = "storage.editor"
  members = [
    "serviceAccount:${yandex_iam_service_account.terraform.id}",
  ]
}

output "state_bucket" {
  description = "Имя бакета для удалённого Terraform state."
  value       = yandex_storage_bucket.terraform_state.bucket
}

output "terraform_service_account_id" {
  value = yandex_iam_service_account.terraform.id
}
