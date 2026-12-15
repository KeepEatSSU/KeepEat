variable "tenancy_ocid" {
  description = "테넌시 OCID. 리소스가 모두 루트 컴파트먼트에 있어 컴파트먼트 ID로도 쓴다."
  type        = string
}

variable "region" {
  description = "리소스를 만들 리전"
  type        = string
  default     = "ap-osaka-1"
}

variable "user_ocid" {
  description = "API 키를 발급한 사용자 OCID"
  type        = string
}

variable "fingerprint" {
  description = "API 키 지문"
  type        = string
}

variable "private_key_path" {
  description = "API 개인키 파일 경로"
  type        = string
}

variable "vcn_name" {
  description = "dev 서버를 넣을 기존 VCN 이름"
  type        = string
  default     = "keepeat-vcn"
}

variable "subnet_cidr" {
  description = "dev 서버를 넣을 기존 퍼블릭 서브넷 대역"
  type        = string
  default     = "10.0.0.0/24"
}

variable "dev_ocpus" {
  description = "dev 서버 코어 수"
  type        = number
  default     = 2
}

variable "dev_memory_gbs" {
  description = "dev 서버 메모리(GB)"
  type        = number
  default     = 12
}

variable "ssh_public_key" {
  description = "dev 서버 ubuntu 계정에 등록할 SSH 공개키"
  type        = string
}

variable "dev_fault_domain" {
  description = "dev 서버를 둘 장애 도메인. 비우면 Oracle이 고른다. 자리 부족 오류가 나면 FAULT-DOMAIN-1~3을 바꿔 시도한다."
  type        = string
  default     = null
}

variable "dev_temp_enabled" {
  description = "ARM 서버 자리가 없는 동안 쓰는 임시 dev 서버(keepeat-dev-e2, x86 E2.1)를 만들지 여부. 무료 범위가 없는 유료 사양이다."
  type        = bool
  default     = false
}

variable "dev_temp_ssh_public_key" {
  description = "임시 dev 서버 ubuntu 계정에 등록할 SSH 공개키. dev_temp_enabled 가 true 면 필요하다."
  type        = string
  default     = null
}

variable "dev_ip_instance_name" {
  description = "dev 고정 IP(keepeat-dev-ip)를 붙일 서버 이름. 비우면 고정 IP를 관리하지 않는다. 처음 넣을 때는 기존 고정 IP를 먼저 import 한다."
  type        = string
  default     = null
}
