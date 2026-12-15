locals {
  dev_name  = "keepeat-dev-k3s"
  dev_shape = "VM.Standard.A1.Flex"
}

data "oci_identity_availability_domains" "this" {
  compartment_id = var.tenancy_ocid
}

data "oci_core_vcns" "keepeat" {
  compartment_id = var.tenancy_ocid
  display_name   = var.vcn_name
}

data "oci_core_subnets" "public" {
  compartment_id = var.tenancy_ocid
  vcn_id         = try(data.oci_core_vcns.keepeat.virtual_networks[0].id, null)

  filter {
    name   = "cidr_block"
    values = [var.subnet_cidr]
  }
}

data "oci_core_images" "ubuntu" {
  compartment_id           = var.tenancy_ocid
  operating_system         = "Canonical Ubuntu"
  operating_system_version = "24.04"
  shape                    = local.dev_shape
  sort_by                  = "TIMECREATED"
  sort_order               = "DESC"
}

resource "oci_core_instance" "dev" {
  compartment_id      = var.tenancy_ocid
  availability_domain = data.oci_identity_availability_domains.this.availability_domains[0].name
  fault_domain        = var.dev_fault_domain
  display_name        = local.dev_name
  shape               = local.dev_shape
  freeform_tags       = merge(local.common_tags, { environment = "dev" })

  shape_config {
    ocpus         = var.dev_ocpus
    memory_in_gbs = var.dev_memory_gbs
  }

  source_details {
    source_type = "image"
    source_id   = data.oci_core_images.ubuntu.images[0].id
  }

  create_vnic_details {
    subnet_id        = data.oci_core_subnets.public.subnets[0].id
    display_name     = local.dev_name
    assign_public_ip = var.dev_ip_instance_name != local.dev_name
  }

  metadata = {
    ssh_authorized_keys = var.ssh_public_key
  }

  lifecycle {
    ignore_changes = [source_details[0].source_id]

    precondition {
      condition     = length(data.oci_core_vcns.keepeat.virtual_networks) == 1
      error_message = "이름이 ${var.vcn_name} 인 VCN이 정확히 하나여야 합니다."
    }

    precondition {
      condition     = length(data.oci_core_subnets.public.subnets) == 1
      error_message = "${var.vcn_name} 안에 대역이 ${var.subnet_cidr} 인 서브넷이 정확히 하나여야 합니다."
    }

    precondition {
      condition     = length(data.oci_core_images.ubuntu.images) > 0
      error_message = "${local.dev_shape} 에서 쓸 수 있는 Ubuntu 24.04 이미지를 찾지 못했습니다."
    }
  }
}
