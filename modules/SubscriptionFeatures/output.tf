output "feature_ids" {
  description = "Feature registration ARM IDs, keyed by the input map."
  value       = { for key, feature in azapi_resource.this : key => feature.id }
}

output "feature_states" {
  description = "Actual properties.state returned by Azure, not the requested body. Missing response state is null and fails readiness."
  value       = { for key, feature in azapi_resource.this : key => try(feature.output.properties.state, null) }
}

output "all_registered" {
  description = "True only when every observed feature state is Registered; true for the empty map. Require a fresh successful foundation run, not cached outputs from a failed run."
  value       = alltrue([for feature in azapi_resource.this : try(feature.output.properties.state == "Registered", false)])
}
