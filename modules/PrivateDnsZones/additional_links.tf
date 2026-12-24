# Keep the AVM's zones and default links untouched. Its per-zone link input
# uses pre-expansion catalog keys (e.g. static-web-app partitions), whereas this
# contract accepts every final key exposed by private_dns_zone_resource_ids.
locals {
  additional_virtual_network_links = merge({}, [
    for zone_key, links in var.additional_virtual_network_links : {
      for link_key, link in coalesce(links, {}) : "${zone_key}/${link_key}" => {
        zone_key                    = zone_key
        link_key                    = link_key
        virtual_network_resource_id = link.virtual_network_resource_id
        resolution_policy           = link.resolution_policy
      } if link != null
    }
  ]...)
}

resource "azapi_resource" "additional_virtual_network_link" {
  for_each = local.additional_virtual_network_links

  type      = "Microsoft.Network/privateDnsZones/virtualNetworkLinks@2024-06-01"
  name      = "vnet_link-${each.value.zone_key}-${each.value.link_key}"
  location  = "global"
  parent_id = lookup(module.private_dns_zones.private_dns_zone_resource_ids, each.value.zone_key, null)
  body = {
    properties = {
      registrationEnabled = false
      resolutionPolicy    = each.value.resolution_policy
      virtualNetwork = {
        id = each.value.virtual_network_resource_id
      }
    }
  }
  tags = merge(var.tags, {
    CreatedOn = formatdate("DD-MM-YYYY hh:mm", timeadd(time_static.time.id, "1h"))
  })
}
