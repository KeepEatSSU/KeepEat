output "dev_public_ip" {
  description = "dev 서버 공인 IP"
  value       = oci_core_instance.dev.public_ip
}

output "dev_ssh" {
  description = "dev 서버 접속 명령"
  value       = "ssh ubuntu@${oci_core_instance.dev.public_ip}"
}

output "dev_temp_public_ip" {
  description = "임시 dev 서버 공인 IP. 만들지 않았으면 null"
  value       = one(oci_core_instance.dev_temp[*].public_ip)
}

output "dev_temp_ssh" {
  description = "임시 dev 서버 접속 명령. 만들지 않았으면 null"
  value       = one([for instance in oci_core_instance.dev_temp : "ssh ubuntu@${instance.public_ip}"])
}

output "dev_ip" {
  description = "dev 고정 IP. 관리하지 않으면 null"
  value       = one(oci_core_public_ip.dev[*].ip_address)
}

output "month_spend" {
  description = "계정 예산에 집계된 이번 달 요금과 예상 요금. 계정 결제 통화 기준"
  value = [for budget in data.oci_budget_budgets.all.budgets : {
    budget   = budget.display_name
    amount   = budget.amount
    actual   = budget.actual_spend
    forecast = budget.forecasted_spend
    as_of    = budget.time_spend_computed
  }]
}

output "dev_image" {
  description = "dev 서버를 만들 때 쓰는 OS 이미지"
  value       = try(data.oci_core_images.ubuntu.images[0].display_name, null)
}
