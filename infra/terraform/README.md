# Oracle Cloud 인프라 (Terraform)

dev 서버 `keepeat-dev`와 dev 고정 IP를 코드로 관리합니다.
네트워크(`keepeat-vcn`)와 계정 예산은 읽기만 하고, 운영 서버(`keepeat-server`)는 다루지 않습니다.

## 구성

| 파일 | 내용 |
| --- | --- |
| `dev-server.tf` | dev 서버 `keepeat-dev`. ARM(A1 Flex), 기본 2코어·12GB, Ubuntu 24.04, 운영과 같은 퍼블릭 서브넷 |
| `dev-ip.tf` | dev 고정 IP `keepeat-dev-ip`를 dev 서버에 붙임. `dev-api.keep3at.cloud`가 가리키는 주소 |
| `retry-apply.sh` | ARM 서버 자리가 날 때까지 `apply`를 반복하는 스크립트 |
| `budget.tf` | 콘솔에서 만든 계정 예산 조회. 이번 달 요금을 출력하는 데만 사용 |
| `tests/plan.tftest.hcl` | 모의 데이터로 구성을 검증하는 테스트. Oracle 접속 없이 실행 |

## 준비

1. Terraform 1.5 이상. `terraform test`는 1.17.2에서 확인했습니다.
2. Oracle API 키: 콘솔 프로필 → 사용자 설정 → API 키 추가. 개인키 파일은 저장소 밖에 두고 본인만 읽게 합니다(`chmod 600`).
3. `terraform.tfvars.example`을 `terraform.tfvars`로 복사하고 값을 채웁니다. 이 파일은 커밋하지 않습니다.

| 변수 | 내용 |
| --- | --- |
| `tenancy_ocid`, `user_ocid`, `fingerprint` | API 키를 추가할 때 콘솔이 보여주는 구성 파일 미리보기의 `tenancy`, `user`, `fingerprint` |
| `private_key_path` | 내려받은 API 개인키 파일 경로 |
| `ssh_public_key` | dev 서버 `ubuntu` 계정에 등록할 공개키. 서버를 만들 때만 적용됨. 이미 만든 서버의 키는 서버의 `~/.ssh/authorized_keys`에서 바꿈 |
| `dev_ocpus`, `dev_memory_gbs` | dev 서버 사양. 기본 2, 12 |
| `dev_fault_domain` | dev 서버를 둘 장애 도메인. 기본은 Oracle이 선택 |

## 실행

```bash
terraform init
terraform test
terraform plan
terraform apply
```

`plan` 결과에서 만들거나 바꾸는 대상을 확인한 뒤 `apply` 합니다.

## 서버를 다시 만들 때

ARM 서버는 지우면 자리가 없어 바로 다시 만들지 못할 수 있습니다. 2026-12-16에는 여러 번 거절된 뒤 `retry-apply.sh`로 만들어졌습니다.
그래서 dev 서버와 고정 IP에 `prevent_destroy`를 걸어 두었습니다. 지우려면 그 줄을 먼저 지웁니다.

1. `Out of host capacity` 오류는 리전에 ARM 서버 자리가 없다는 뜻입니다. 자리가 날 때까지 반복하려면 `retry-apply.sh`를 씁니다.
   확인 없이 `apply` 하므로 `plan` 결과를 먼저 봅니다.

   ```bash
   ./retry-apply.sh
   ```

   - 장애 도메인을 바꿔 가며 3~10분 간격으로 시도하고, 서버가 만들어지면 끝납니다.
   - 기본 8시간 동안 시도합니다. 시간은 초 단위로 넘깁니다(`./retry-apply.sh 3600`).
   - 자리 부족이 아닌 오류가 나면 내용을 출력하고 멈춥니다. 직접 멈출 때는 `Ctrl+C`.
   - 같은 서버를 콘솔이나 다른 스크립트로 동시에 만들지 않습니다. 둘 다 성공하면 서버가 두 대 생깁니다.
2. 새 서버에 K3s를 설치합니다(`infra/k8s/README.md`의 새 서버 절차).
3. 고정 IP가 새 서버에 붙으므로 DNS와 GitHub 시크릿 `DEV_HOST`는 그대로 둡니다. 호스트 키가 달라지므로 `DEV_SSH_KNOWN_HOSTS`만 바꿉니다.

## 비용

- Oracle 문서의 ARM 무료 범위는 계정 전체 월 1,500 OCPU시간·9,000GB시간입니다. 2코어·12GB 한 대를 한 달 켜 둔 양입니다.
- 운영과 dev 두 대를 한 달 내내 켜면 이 범위를 넘습니다. 2026-12 가격표 기준 넘은 만큼 월 최대 약 39 SGD입니다.
- 가격표와 한국어 안내 페이지에는 3,000 OCPU시간·18,000GB시간까지 무료로 나와 있습니다. 어느 쪽이 적용되는지는 확인되지 않았습니다.
- 디스크는 서버당 47GB이고 계정 전체 200GB까지 무료입니다.
- 계정 예산과 알림은 콘솔(청구 및 비용 관리 → 예산)에서 관리합니다. 계정에 대상이 같은 예산은 하나만 만들 수 있습니다.
- 이번 달 요금 확인: `terraform refresh` 후 `terraform output month_spend`. 금액 단위는 계정 결제 통화입니다.
- 사양을 줄이려면 `terraform.tfvars`에 `dev_ocpus`, `dev_memory_gbs`를 적고 `apply` 합니다. 서버가 재시작됩니다.

## 상태 파일

- `terraform.tfstate`는 이 폴더에 로컬로 저장되고 커밋하지 않습니다.
- 이 파일이 없으면 Terraform이 기존 서버와 고정 IP를 모릅니다. 그 상태에서 `apply` 하면 하나씩 더 만듭니다.
- 파일을 잃었으면 먼저 가져옵니다.

  ```bash
  terraform import oci_core_instance.dev <인스턴스 OCID>
  terraform import oci_core_public_ip.dev <고정 IP OCID>
  ```
