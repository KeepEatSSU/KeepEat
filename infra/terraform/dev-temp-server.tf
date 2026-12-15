locals {
  dev_temp_name  = "keepeat-dev-e2"
  dev_temp_shape = "VM.Standard.E2.1"
}

data "oci_core_images" "ubuntu_x86" {
  compartment_id           = var.tenancy_ocid
  operating_system         = "Canonical Ubuntu"
  operating_system_version = "24.04"
  shape                    = local.dev_temp_shape
  sort_by                  = "TIMECREATED"
  sort_order               = "DESC"
}

resource "oci_core_instance" "dev_temp" {
  count = var.dev_temp_enabled ? 1 : 0

  compartment_id      = var.tenancy_ocid
  availability_domain = data.oci_identity_availability_domains.this.availability_domains[0].name
  display_name        = local.dev_temp_name
  shape               = local.dev_temp_shape
  freeform_tags       = merge(local.common_tags, { environment = "dev", lifetime = "temporary" })

  source_details {
    source_type = "image"
    source_id   = data.oci_core_images.ubuntu_x86.images[0].id
  }

  create_vnic_details {
    subnet_id        = data.oci_core_subnets.public.subnets[0].id
    display_name     = local.dev_temp_name
    assign_public_ip = var.dev_ip_instance_name != local.dev_temp_name
  }

  metadata = {
    ssh_authorized_keys = var.dev_temp_ssh_public_key
  }

  lifecycle {
    ignore_changes = [source_details[0].source_id]

    precondition {
      condition     = var.dev_temp_ssh_public_key != null
      error_message = "dev_temp_enabled 가 true 면 dev_temp_ssh_public_key 를 넣어야 합니다."
    }

    precondition {
      condition     = length(data.oci_core_vcns.keepeat.virtual_networks) == 1
      error_message = "이름이 ${var.vcn_name} 인 VCN이 정확히 하나여야 합니다."
    }

    precondition {
      condition     = length(data.oci_core_subnets.public.subnets) == 1
      error_message = "${var.vcn_name} 안에 대역이 ${var.subnet_cidr} 인 서브넷이 정확히 하나여야 합니다."
    }

    precondition {
      condition     = length(data.oci_core_images.ubuntu_x86.images) > 0
      error_message = "${local.dev_temp_shape} 에서 쓸 수 있는 Ubuntu 24.04 이미지를 찾지 못했습니다."
    }
  }
}
