mock_provider "oci" {
  mock_data "oci_identity_availability_domains" {
    defaults = {
      availability_domains = [{ name = "test:AP-OSAKA-1-AD-1" }]
    }
  }

  mock_data "oci_core_vcns" {
    defaults = {
      virtual_networks = [{ id = "ocid1.vcn.test" }]
    }
  }

  mock_data "oci_core_subnets" {
    defaults = {
      subnets = [{ id = "ocid1.subnet.test", cidr_block = "10.0.0.0/24" }]
    }
  }

  mock_data "oci_core_images" {
    defaults = {
      images = [
        { id = "ocid1.image.newest", display_name = "Canonical-Ubuntu-24.04-aarch64-newest" },
        { id = "ocid1.image.older", display_name = "Canonical-Ubuntu-24.04-aarch64-older" },
      ]
    }
  }

  mock_data "oci_core_instances" {
    defaults = {
      instances = [{ id = "ocid1.instance.target" }]
    }
  }

  mock_data "oci_core_vnic_attachments" {
    defaults = {
      vnic_attachments = [{ vnic_id = "ocid1.vnic.target" }]
    }
  }

  mock_data "oci_core_private_ips" {
    defaults = {
      private_ips = [{ id = "ocid1.privateip.target" }]
    }
  }

  mock_data "oci_budget_budgets" {
    defaults = {
      budgets = [{ display_name = "test-budget", amount = 1, actual_spend = 0.5, forecasted_spend = 2 }]
    }
  }
}

variables {
  tenancy_ocid     = "ocid1.tenancy.test"
  user_ocid        = "ocid1.user.test"
  fingerprint      = "00:11:22:33:44:55:66:77:88:99:aa:bb:cc:dd:ee:ff"
  private_key_path = "/dev/null"
  ssh_public_key   = "ssh-ed25519 AAAAtest test@example.com"

  dev_temp_enabled        = false
  dev_temp_ssh_public_key = null
  dev_ip_instance_name    = null
}

run "defaults" {
  command = plan

  assert {
    condition     = oci_core_instance.dev.shape == "VM.Standard.A1.Flex"
    error_message = "dev 서버는 A1 Flex 여야 한다."
  }

  assert {
    condition     = oci_core_instance.dev.shape_config[0].ocpus == 2 && oci_core_instance.dev.shape_config[0].memory_in_gbs == 12
    error_message = "기본 사양은 2코어·12GB 여야 한다."
  }

  assert {
    condition     = oci_core_instance.dev.source_details[0].source_id == "ocid1.image.newest"
    error_message = "가장 최근 이미지를 써야 한다."
  }

  assert {
    condition     = oci_core_instance.dev.create_vnic_details[0].subnet_id == "ocid1.subnet.test"
    error_message = "기존 퍼블릭 서브넷에 들어가야 한다."
  }

  assert {
    condition     = oci_core_instance.dev.metadata["ssh_authorized_keys"] == var.ssh_public_key
    error_message = "입력한 SSH 공개키가 등록돼야 한다."
  }

  assert {
    condition     = oci_core_instance.dev.freeform_tags["environment"] == "dev"
    error_message = "dev 서버에 environment 태그가 붙어야 한다."
  }

  assert {
    condition     = output.month_spend[0].actual == 0.5 && output.month_spend[0].forecast == 2
    error_message = "계정 예산에 집계된 요금을 출력해야 한다."
  }

  assert {
    condition     = length(oci_core_instance.dev_temp) == 0
    error_message = "임시 dev 서버는 켜지 않으면 만들지 않아야 한다."
  }

  assert {
    condition     = length(oci_core_public_ip.dev) == 0
    error_message = "서버 이름을 넣지 않으면 고정 IP를 관리하지 않아야 한다."
  }

  assert {
    condition     = oci_core_instance.dev.create_vnic_details[0].assign_public_ip == "true"
    error_message = "고정 IP를 붙이지 않는 서버는 임시 공인 IP를 받아야 한다."
  }
}

run "temp_server" {
  command = plan

  variables {
    dev_temp_enabled        = true
    dev_temp_ssh_public_key = "ssh-rsa AAAAtemp temp@example.com"
  }

  assert {
    condition     = length(oci_core_instance.dev_temp) == 1
    error_message = "켜면 임시 dev 서버를 한 대 만들어야 한다."
  }

  assert {
    condition     = oci_core_instance.dev_temp[0].shape == "VM.Standard.E2.1" && oci_core_instance.dev_temp[0].display_name == "keepeat-dev-e2"
    error_message = "임시 dev 서버는 E2.1 사양에 이름이 keepeat-dev-e2 여야 한다."
  }

  assert {
    condition     = oci_core_instance.dev_temp[0].metadata["ssh_authorized_keys"] == "ssh-rsa AAAAtemp temp@example.com"
    error_message = "임시 dev 서버에는 전용 SSH 공개키가 등록돼야 한다."
  }

  assert {
    condition     = oci_core_instance.dev_temp[0].create_vnic_details[0].subnet_id == "ocid1.subnet.test"
    error_message = "임시 dev 서버도 기존 퍼블릭 서브넷에 들어가야 한다."
  }

  assert {
    condition     = oci_core_instance.dev_temp[0].freeform_tags["lifetime"] == "temporary"
    error_message = "임시 dev 서버에 lifetime 태그가 붙어야 한다."
  }

  assert {
    condition     = oci_core_instance.dev.shape == "VM.Standard.A1.Flex"
    error_message = "임시 서버를 켜도 ARM dev 서버 계획은 그대로여야 한다."
  }
}

run "temp_server_without_key" {
  command = plan

  variables {
    dev_temp_enabled = true
  }

  expect_failures = [oci_core_instance.dev_temp]
}

run "temp_server_missing_image" {
  command = plan

  variables {
    dev_temp_enabled        = true
    dev_temp_ssh_public_key = "ssh-rsa AAAAtemp temp@example.com"
  }

  override_data {
    target = data.oci_core_images.ubuntu_x86
    values = {
      images = []
    }
  }

  expect_failures = [oci_core_instance.dev_temp]
}

run "dev_ip_on_temp_server" {
  command = plan

  variables {
    dev_temp_enabled        = true
    dev_temp_ssh_public_key = "ssh-rsa AAAAtemp temp@example.com"
    dev_ip_instance_name    = "keepeat-dev-e2"
  }

  assert {
    condition     = length(oci_core_public_ip.dev) == 1 && oci_core_public_ip.dev[0].lifetime == "RESERVED" && oci_core_public_ip.dev[0].display_name == "keepeat-dev-ip"
    error_message = "서버 이름을 넣으면 고정 IP keepeat-dev-ip 를 관리해야 한다."
  }

  assert {
    condition     = oci_core_public_ip.dev[0].private_ip_id == "ocid1.privateip.target"
    error_message = "고정 IP는 이름으로 찾은 서버의 사설 IP에 붙어야 한다."
  }

  assert {
    condition     = oci_core_instance.dev_temp[0].create_vnic_details[0].assign_public_ip == "false"
    error_message = "고정 IP를 받는 서버는 임시 공인 IP를 받지 않아야 한다."
  }

  assert {
    condition     = oci_core_instance.dev.create_vnic_details[0].assign_public_ip == "true"
    error_message = "고정 IP를 받지 않는 서버는 임시 공인 IP를 그대로 받아야 한다."
  }
}

run "dev_ip_on_arm_server" {
  command = plan

  variables {
    dev_temp_enabled        = true
    dev_temp_ssh_public_key = "ssh-rsa AAAAtemp temp@example.com"
    dev_ip_instance_name    = "keepeat-dev-k3s"
  }

  assert {
    condition     = oci_core_instance.dev.create_vnic_details[0].assign_public_ip == "false"
    error_message = "고정 IP를 받는 ARM 서버는 임시 공인 IP를 받지 않아야 한다."
  }

  assert {
    condition     = oci_core_instance.dev_temp[0].create_vnic_details[0].assign_public_ip == "true"
    error_message = "고정 IP를 내준 임시 서버는 임시 공인 IP를 받아야 한다."
  }
}

run "dev_ip_on_unmanaged_server" {
  command = plan

  variables {
    dev_ip_instance_name = "keepeat-dev"
  }

  assert {
    condition     = oci_core_public_ip.dev[0].private_ip_id == "ocid1.privateip.target"
    error_message = "Terraform이 만들지 않은 서버도 이름으로 찾아 고정 IP를 붙일 수 있어야 한다."
  }

  assert {
    condition     = oci_core_instance.dev.create_vnic_details[0].assign_public_ip == "true"
    error_message = "다른 서버가 고정 IP를 받아도 ARM 서버 계획은 그대로여야 한다."
  }
}

run "dev_ip_target_missing" {
  command = plan

  variables {
    dev_ip_instance_name = "no-such-server"
  }

  override_data {
    target = data.oci_core_instances.dev_ip_target
    values = {
      instances = []
    }
  }

  expect_failures = [oci_core_public_ip.dev]
}

run "size_and_fault_domain" {
  command = plan

  variables {
    dev_ocpus        = 1
    dev_memory_gbs   = 6
    dev_fault_domain = "FAULT-DOMAIN-2"
  }

  assert {
    condition     = oci_core_instance.dev.shape_config[0].ocpus == 1 && oci_core_instance.dev.shape_config[0].memory_in_gbs == 6
    error_message = "사양 변수가 서버에 반영돼야 한다."
  }

  assert {
    condition     = oci_core_instance.dev.fault_domain == "FAULT-DOMAIN-2"
    error_message = "장애 도메인 변수가 서버에 반영돼야 한다."
  }
}

run "missing_vcn" {
  command = plan

  override_data {
    target = data.oci_core_vcns.keepeat
    values = {
      virtual_networks = []
    }
  }

  expect_failures = [oci_core_instance.dev]
}

run "missing_subnet" {
  command = plan

  override_data {
    target = data.oci_core_subnets.public
    values = {
      subnets = []
    }
  }

  expect_failures = [oci_core_instance.dev]
}

run "missing_image" {
  command = plan

  override_data {
    target = data.oci_core_images.ubuntu
    values = {
      images = []
    }
  }

  expect_failures = [oci_core_instance.dev]
}
