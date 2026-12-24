import io
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from provider_inventory import check_registry, inventory, older_pessimistic_majors


class ProviderInventoryTest(unittest.TestCase):
    def test_requirements_belong_to_the_declaring_module_and_provider(self):
        with TemporaryDirectory() as tmp:
            modules = Path(tmp)
            example = modules / "Gateway"
            example.mkdir()
            (example / "providers.tf").write_text("""
terraform {
  required_version = ">= 1.12.0"
  required_providers {
    azurerm = { version = "~> 4.81", source = "hashicorp/azurerm" }
    azuread = { source = "hashicorp/azuread", version = "~> 3.8" }
    time    = { source = "hashicorp/time", version = ">= 0.9.0" }
    api = {
      source = "registry.terraform.io/Azure/azapi"
      configuration_aliases = [api.secondary]
    }
    random = "~> 3.0"
  }
}
module "shared" {
  source = "example/shared/azurerm"
  version = "~> 1.0"
}
""", encoding="utf-8")
            dns = modules / "DNS"
            dns.mkdir()
            (dns / "main.tf").write_text("""
terraform {
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = ">= 4.2, < 5.0" }
  }
}
""", encoding="utf-8")
            fixture = example / "tests" / "fixtures"
            fixture.mkdir(parents=True)
            (fixture / "version.tf").write_text('terraform { required_providers { azurerm = "~> 2.0" } }')
            rows = list(inventory(modules))
        self.assertEqual([(row["module"], row["provider"], row["constraint"]) for row in rows], [
            ("DNS", "hashicorp/azurerm", ">= 4.2, < 5.0"),
            ("Gateway", "azure/azapi", None),
            ("Gateway", "hashicorp/azuread", "~> 3.8"),
            ("Gateway", "hashicorp/azurerm", "~> 4.81"),
            ("Gateway", "hashicorp/random", "~> 3.0"),
            ("Gateway", "hashicorp/time", ">= 0.9.0"),
        ])

    def test_ticket_uses_only_constraints_of_the_watched_provider(self):
        rows = [
            {"module": "Gateway", "provider": "hashicorp/azurerm", "constraint": "~> 4.81"},
            {"module": "DNS", "provider": "hashicorp/azurerm", "constraint": "~> 4.0"},
            {"module": "Gateway", "provider": "hashicorp/azuread", "constraint": "~> 3.8"},
            {"module": "Gateway", "provider": "hashicorp/time", "constraint": ">= 0.9.0"},
        ]
        versions = [io.BytesIO(b'{"version":"5.0.1"}'), io.BytesIO(b'{"version":"2.9.0"}'),
                    io.BytesIO(b'{"version":"1.0.0"}')]
        with patch("provider_inventory.urlopen", side_effect=versions), \
                patch("provider_inventory.subprocess.run") as ticket, patch("sys.stdout", new_callable=io.StringIO):
            check_registry(rows)
        ticket.assert_called_once()
        args = ticket.call_args.args[0]
        self.assertIn("--required", args)
        self.assertIn("[Renovate] hashicorp/azurerm v5.x available — pinned ~> 4.x", args)
        self.assertTrue(ticket.call_args.kwargs["check"])

    def test_distinct_older_major_bounds(self):
        constraints = ["~> 3.8", ">= 4.0, ~> 4.2.3", "~>4.81", "~> 5.0", ">= 0.9.0"]
        self.assertEqual(older_pessimistic_majors(constraints, 5), [3, 4])
