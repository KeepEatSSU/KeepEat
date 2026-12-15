locals {
  dev_ip_name      = "keepeat-dev-ip"
  dev_ip_enabled   = var.dev_ip_instance_name != null
  dev_ip_instances = try(data.oci_core_instances.dev_ip_target[0].instances, [])
  dev_ip_found     = length(local.dev_ip_instances) == 1
}

data "oci_core_instances" "dev_ip_target" {
  count = local.dev_ip_enabled ? 1 : 0

  compartment_id = var.tenancy_ocid
  display_name   = var.dev_ip_instance_name

  filter {
    name   = "state"
    values = ["PROVISIONING", "STARTING", "RUNNING", "STOPPING", "STOPPED"]
  }
}

data "oci_core_vnic_attachments" "dev_ip_target" {
  count = local.dev_ip_found ? 1 : 0

  compartment_id = var.tenancy_ocid
  instance_id    = local.dev_ip_instances[0].id
}

data "oci_core_private_ips" "dev_ip_target" {
  count = local.dev_ip_found ? 1 : 0

  vnic_id = data.oci_core_vnic_attachments.dev_ip_target[0].vnic_attachments[0].vnic_id
}

resource "oci_core_public_ip" "dev" {
  count = local.dev_ip_enabled ? 1 : 0

  compartment_id = var.tenancy_ocid
  lifetime       = "RESERVED"
  display_name   = local.dev_ip_name
  private_ip_id  = one(data.oci_core_private_ips.dev_ip_target[*].private_ips[0].id)

  depends_on = [oci_core_instance.dev_temp]

  lifecycle {
    prevent_destroy = true

    precondition {
      condition     = local.dev_ip_found
      error_message = "이름이 ${var.dev_ip_instance_name} 인 서버가 정확히 하나여야 합니다."
    }
  }
}
