resource "yandex_resourcemanager_folder_iam_member" "bastion" {
  for_each = toset(["compute.editor", "vpc.securityGroups.user"])

  folder_id = var.folder_id
  role      = each.key
  member    = "serviceAccount:${yandex_iam_service_account.terraform.id}"
}
