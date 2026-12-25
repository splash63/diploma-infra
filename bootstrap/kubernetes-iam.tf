resource "yandex_iam_service_account" "kubernetes" {
  for_each = toset(["cluster", "nodes"])

  folder_id = var.folder_id
  name      = "diploma-k8s-${each.key}"
}

resource "yandex_resourcemanager_folder_iam_member" "terraform_kubernetes" {
  for_each = toset(["k8s.editor", "vpc.publicAdmin", "vpc.securityGroups.admin"])

  folder_id = var.folder_id
  role      = each.key
  member    = "serviceAccount:${yandex_iam_service_account.terraform.id}"
}

resource "yandex_resourcemanager_folder_iam_member" "kubernetes_cluster" {
  for_each = toset(["k8s.clusters.agent", "vpc.publicAdmin", "load-balancer.admin"])

  folder_id = var.folder_id
  role      = each.key
  member    = "serviceAccount:${yandex_iam_service_account.kubernetes["cluster"].id}"
}

resource "yandex_iam_service_account_iam_member" "terraform_uses_kubernetes_accounts" {
  for_each = yandex_iam_service_account.kubernetes

  service_account_id = each.value.id
  role               = "iam.serviceAccounts.user"
  member             = "serviceAccount:${yandex_iam_service_account.terraform.id}"
}

output "kubernetes_cluster_service_account_id" {
  value = yandex_iam_service_account.kubernetes["cluster"].id
}

output "kubernetes_node_service_account_id" {
  value = yandex_iam_service_account.kubernetes["nodes"].id
}
