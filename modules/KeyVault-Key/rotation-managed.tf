# Terraform lifecycle settings are static, so the opt-in mode needs its own
# address. Keep the key arguments identical to the historical resource.
resource "azurerm_key_vault_key" "rotation_managed" {
  for_each = { for k, v in var.keys : k => v if v.rotation_manages_expiration }

  name         = each.value.name
  key_vault_id = each.value.key_vault_id
  key_type     = each.value.key_type
  # RSA keys default to 2048 (Azure minimum, current best-practice for
  # workload secrets — bump to 3072/4096 explicitly when needed). EC
  # keys ignore key_size.
  key_size = each.value.key_size != null ? each.value.key_size : (
    contains(["RSA", "RSA-HSM"], each.value.key_type) ? 2048 : null
  )
  curve    = each.value.curve
  key_opts = sort(each.value.key_opts)

  not_before_date = each.value.not_before_date
  expiration_date = coalesce(each.value.expiration_date, time_offset.expiry_plus_2y.rfc3339)

  tags = merge(
    var.tags,
    each.value.tags,
    {
      CreatedOn = formatdate("DD-MM-YYYY hh:mm", timeadd(time_static.time.id, "1h"))
    }
  )

  dynamic "rotation_policy" {
    for_each = each.value.rotation_policy != null ? [each.value.rotation_policy] : []
    content {
      expire_after         = rotation_policy.value.expire_after
      notify_before_expiry = rotation_policy.value.notify_before_expiry

      dynamic "automatic" {
        for_each = rotation_policy.value.automatic != null ? [rotation_policy.value.automatic] : []
        content {
          time_after_creation = automatic.value.time_after_creation
          time_before_expiry  = automatic.value.time_before_expiry
        }
      }
    }
  }
  # Creation still uses expiration_date. Afterwards Azure owns only this field;
  # policy, operations, tags and every other key argument remain managed.
  lifecycle {
    ignore_changes = [expiration_date]
  }
}
