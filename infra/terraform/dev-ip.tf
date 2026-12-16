data "oci_core_vnic_attachments" "dev" {
  compartment_id = var.tenancy_ocid
  instance_id    = oci_core_instance.dev.id
}

data "oci_core_private_ips" "dev" {
  vnic_id = data.oci_core_vnic_attachments.dev.vnic_attachments[0].vnic_id
}

resource "oci_core_public_ip" "dev" {
  compartment_id = var.tenancy_ocid
  lifetime       = "RESERVED"
  display_name   = "keepeat-dev-ip"
  private_ip_id  = data.oci_core_private_ips.dev.private_ips[0].id

  lifecycle {
    prevent_destroy = true
  }
}
