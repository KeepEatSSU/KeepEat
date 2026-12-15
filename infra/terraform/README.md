# Oracle Cloud 인프라 (Terraform)

dev 서버와 dev 고정 IP를 코드로 관리합니다.
운영 서버(`keepeat-server`), 네트워크(`keepeat-vcn`), 계정 예산은 읽기만 하고 변경하지 않습니다.

## 구성

| 파일 | 내용 |
| --- | --- |
| `dev-server.tf` | dev 서버 `keepeat-dev-k3s`. ARM(A1 Flex), 기본 2코어·12GB, Ubuntu 24.04, 운영과 같은 퍼블릭 서브넷 |
| `dev-temp-server.tf` | 임시 dev 서버 `keepeat-dev-e2`. x86(E2.1), 2 vCPU·8GB, Ubuntu 24.04. 기본은 만들지 않음 |
| `dev-ip.tf` | dev 고정 IP `keepeat-dev-ip`를 붙일 서버 지정. 기본은 관리하지 않음 |
| `retry-apply.sh` | ARM 서버 자리가 날 때까지 `apply`를 반복하는 스크립트 |
| `budget.tf` | 콘솔에서 만든 계정 예산 조회. 이번 달 요금을 출력하는 데만 사용 |
| `tests/plan.tftest.hcl` | 모의 데이터로 계획을 검증하는 테스트. Oracle 접속 없이 실행 |

## 준비

1. Terraform 1.5 이상 (`terraform test`는 1.7 이상)
2. Oracle API 키: 콘솔 프로필 → 사용자 설정 → API 키 추가. 개인키 파일은 저장소 밖에 두고 본인만 읽게 합니다(`chmod 600`).
3. `terraform.tfvars.example`을 `terraform.tfvars`로 복사하고 값을 채웁니다. 이 파일은 커밋하지 않습니다.

| 변수 | 내용 |
| --- | --- |
| `tenancy_ocid`, `user_ocid`, `fingerprint` | API 키를 추가할 때 콘솔이 보여주는 구성 파일 미리보기의 `tenancy`, `user`, `fingerprint` |
| `private_key_path` | 내려받은 API 개인키 파일 경로 |
| `ssh_public_key` | dev 서버 `ubuntu` 계정에 등록할 공개키 |
| `dev_ocpus`, `dev_memory_gbs` | dev 서버 사양. 기본 2, 12 |
| `dev_fault_domain` | dev 서버를 둘 장애 도메인. 기본은 Oracle이 선택 |
| `dev_temp_enabled` | 임시 dev 서버를 만들지 여부. 기본 `false` |
| `dev_temp_ssh_public_key` | 임시 dev 서버 `ubuntu` 계정에 등록할 공개키. `dev_temp_enabled`가 `true`면 필요 |
| `dev_ip_instance_name` | dev 고정 IP를 붙일 서버 이름. 기본은 고정 IP를 관리하지 않음 |

## 실행

```bash
terraform init
terraform test
terraform plan
terraform apply
```

`plan` 결과에서 만들거나 바꾸는 대상을 확인한 뒤 `apply` 합니다.

`Out of host capacity` 오류는 리전에 ARM 서버 자리가 없다는 뜻입니다. 시간을 두고 다시 실행하거나 장애 도메인을 바꿔 봅니다.

```bash
terraform apply -var dev_fault_domain=FAULT-DOMAIN-2
```

자리가 날 때까지 반복하려면 `retry-apply.sh`를 씁니다. 확인 없이 `apply` 하므로 `plan` 결과를 먼저 봅니다.

```bash
./retry-apply.sh
```

- 장애 도메인을 바꿔 가며 3~10분 간격으로 시도하고, 서버가 만들어지면 끝납니다.
- 기본 8시간 동안 시도합니다. 시간은 초 단위로 넘깁니다(`./retry-apply.sh 3600`).
- 자리 부족이 아닌 오류가 나면 내용을 출력하고 멈춥니다. 직접 멈출 때는 `Ctrl+C`.
- 같은 서버를 콘솔이나 다른 스크립트로 동시에 만들지 않습니다. 둘 다 성공하면 서버가 두 대 생깁니다.

## 임시 dev 서버

ARM 서버 자리가 없는 동안 쓰는 x86 서버 `keepeat-dev-e2`입니다. ARM 서버가 만들어지면 지웁니다.

- 켜기: `terraform.tfvars`에 `dev_temp_enabled = true`와 `dev_temp_ssh_public_key`를 넣고 `apply`
- 끄기: `dev_temp_enabled = false`로 바꾸고 `apply`. 서버와 디스크가 삭제됩니다.
  고정 IP가 이 서버에 붙어 있으면 먼저 다른 서버로 옮깁니다(아래 dev 고정 IP).
- CPU가 x86이라 운영(ARM)과 다릅니다. OS와 K3s 구성은 운영과 같게 둡니다.

## dev 고정 IP

`dev-api.keep3at.cloud`가 가리키는 고정 IP `keepeat-dev-ip`를 어느 서버에 붙일지 정합니다.

- 처음 한 번: `terraform.tfvars`에 `dev_ip_instance_name`을 넣고, 콘솔에서 만든 고정 IP를 가져옵니다.
  `terraform import 'oci_core_public_ip.dev[0]' <고정 IP OCID>`
- 옮기기: `dev_ip_instance_name`을 받을 서버 이름으로 바꾸고 `apply` 합니다. Terraform이 만들지 않은 서버 이름도 됩니다.
- 받는 서버의 임시 공인 IP는 없어지고 주소가 고정 IP로 바뀝니다. 내준 서버는 공인 IP가 없어집니다.
- 고정 IP만 적용하려면 `terraform apply -target='oci_core_public_ip.dev[0]'`
- ARM 서버(`keepeat-dev-k3s`)로 옮길 때는 임시 공인 IP 해제보다 먼저 실행돼 한 번 실패할 수 있습니다. 다시 `apply` 합니다.
- `dev_ip_instance_name`을 비우면 `plan`이 실패합니다. 고정 IP가 지워지지 않게 막아 둔 것입니다.
  관리를 그만두려면 `terraform state rm 'oci_core_public_ip.dev[0]'`를 먼저 실행합니다.
- 옮긴 뒤 GitHub 시크릿 `DEV_HOST`, `DEV_SSH_KNOWN_HOSTS`를 새 서버 기준으로 바꿉니다.

## 비용

- Oracle 문서의 ARM 무료 범위는 계정 전체 2코어·12GB이고, 운영 서버가 이미 그만큼 씁니다.
- 임시 dev 서버(E2.1)는 무료 범위가 없습니다. 2026-12 가격표 기준 시간당 0.0415 SGD, 한 달 약 31 SGD입니다. 정지해 두면 서버 요금은 나가지 않습니다.
- 계정 예산과 알림은 콘솔(청구 및 비용 관리 → 예산)에서 관리합니다. 계정에 대상이 같은 예산은 하나만 만들 수 있습니다.
- 이번 달 요금 확인: `terraform refresh` 후 `terraform output month_spend`. 금액 단위는 계정 결제 통화입니다.
- 사양을 줄이려면 `terraform.tfvars`에 `dev_ocpus`, `dev_memory_gbs`를 적고 `apply` 합니다. 서버가 재시작됩니다.
- dev 서버 지우기: `terraform destroy -target=oci_core_instance.dev`
- 고정 IP를 관리하는 동안에는 대상 없이 실행하는 `terraform destroy`가 실패합니다. 고정 IP가 지워지지 않게 막아 둔 것입니다.

## 상태 파일

- `terraform.tfstate`는 이 폴더에 로컬로 저장되고 커밋하지 않습니다.
- 이 파일이 없으면 Terraform이 기존 서버를 모릅니다. 그 상태에서 `apply` 하면 서버를 하나 더 만듭니다.
- 파일을 잃었으면 먼저 가져옵니다: `terraform import oci_core_instance.dev <인스턴스 OCID>`
- 임시 dev 서버는 `terraform import 'oci_core_instance.dev_temp[0]' <인스턴스 OCID>`
- dev 고정 IP는 `terraform import 'oci_core_public_ip.dev[0]' <고정 IP OCID>`
