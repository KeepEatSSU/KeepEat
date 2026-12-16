# K3s 서버 (운영·dev)

운영 API(`https://api.keep3at.cloud`)와 dev API(`https://dev-api.keep3at.cloud`)는 각각
Oracle Cloud 서버 한 대의 K3s에서 실행합니다. 두 서버는 같은 매니페스트(`app/`)를 쓰고,
dev는 `dev/`에서 다른 부분만 덮어씁니다.

## 구성

| 경로 | 내용 |
| --- | --- |
| `cluster/bootstrap.sh` | 서버 최초 1회 설정. 방화벽 규칙, K3s, cert-manager, 인증서 발급자 |
| `cluster/traefik-config.yaml` | 실제 클라이언트 IP를 앱까지 전달 |
| `cluster/cluster-issuer.yaml` | Let's Encrypt 인증서 발급자 |
| `app/backend.yaml` | 앱 Deployment(롤링 교체), Service, HPA(2~4개, CPU 70%) |
| `app/postgres.yaml` | PostgreSQL 18 StatefulSet, 디스크 10Gi |
| `app/redis.yaml` | Redis 8 Deployment(파드 1개, 디스크 저장 없음). 요청 횟수 제한에 사용. 앱 파드만 접속 가능 |
| `app/ingress.yaml` | HTTPS 인그레스, HTTP→HTTPS 전환, 외부 차단 경로 |
| `app/db-backup.yaml` | 매일 03:30(KST) DB 백업 CronJob |
| `dev/kustomization.yaml` | dev 서버에서 달라지는 부분 |
| `deploy.sh` | 서버에서 실행하는 배포 스크립트. `OVERLAY`가 `app`(기본)이면 운영, `dev`면 dev 구성 |

## 운영과 dev의 차이

| 항목 | 운영 | dev |
| --- | --- | --- |
| 워크플로 | `deploy.yml` (`main` 머지) | `deploy-demo.yml` (`dev` 머지) |
| 도메인 | `api.keep3at.cloud` | `dev-api.keep3at.cloud` |
| Spring 프로필 | `prod` | `demo` |
| 파드 수(HPA) | 2~4 | 2~3 |
| Swagger | 외부에서 403 | 외부 공개(Basic 인증) |
| 마스터 데이터 | 따로 넣음 | Flyway가 `db/seed`까지 적용 |

`demo` 프로필의 DB 주소(`sslmode=require`)와 `forward-headers-strategy: none`은 이전 데모
서버(외부 DB, Spring이 TLS 직접 종료) 기준입니다. DB 주소는 `dev/kustomization.yaml`의
환경변수로 덮어쓰고, 프록시 헤더 설정은 운영과 같은 값(`app/backend.yaml`의
`SERVER_FORWARD_HEADERS_STRATEGY=native`)을 그대로 씁니다. `SPRING_DATASOURCE_URL`의
`${DB_HOST}` 같은 표기는 Spring이 풉니다.

## 배포 흐름

1. `main`에 머지하면 `.github/workflows/deploy.yml`이, `dev`에 머지하면
   `.github/workflows/deploy-demo.yml`이 실행됩니다.
2. 테스트 → jar → 이미지 빌드 → `ghcr.io/keepeatssu/keepeat-backend:sha-<커밋 7자리>` 푸시
3. 매니페스트와 환경변수 파일을 서버로 보내고 `deploy.sh`를 실행합니다.
4. 새 파드가 준비된 뒤에 기존 파드를 종료합니다. 새 버전이 준비되지 않으면 이전 버전으로 되돌리고 실패로 끝납니다.

PR에서는 운영 워크플로가 이미지 빌드만 확인하고 올리지 않습니다.
dev 워크플로는 수동 실행 때 고른 브랜치를 dev 서버에 배포합니다.

## 롤백

- 운영: GitHub Actions → `Deploy Prod to Oracle` → Run workflow(`main`) → `image_tag`에 이전 태그 입력
- dev: GitHub Actions → `Deploy Demo to Oracle` → Run workflow → `image_tag`에 이전 태그 입력
- 서버에서 직전 버전으로: `kubectl -n keepeat rollout undo deployment/keepeat-backend`

DB 마이그레이션은 되돌리지 않습니다. 이전 버전이 현재 스키마에서 동작하는지 먼저 확인합니다.

## GitHub 시크릿

| 이름 | 용도 |
| --- | --- |
| `PROD_HOST`, `PROD_SSH_USER`, `PROD_SSH_KEY`, `PROD_SSH_KNOWN_HOSTS` | 운영 서버 접속(배포 전용 키, 서버 호스트 키) |
| `PROD_DB_NAME`, `PROD_DB_USER`, `PROD_DB_PASSWORD` | 운영 DB |
| `JWT_SECRET_KEY` | 운영 JWT 서명 키 |
| `PROD_GOOGLE_CLIENT_ID`, `PROD_GOOGLE_CLIENT_SECRET` | 운영 전용 구글 OAuth 클라이언트. 없으면 `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` 사용 |
| `DEV_HOST`, `DEV_SSH_USER`, `DEV_SSH_KEY`, `DEV_SSH_KNOWN_HOSTS` | dev 서버 접속(배포 전용 키, 서버 호스트 키) |
| `DEV_DB_NAME`, `DEV_DB_USER`, `DEV_DB_PASSWORD` | dev DB |
| `DEMO_JWT_SECRET_KEY`, `DEMO_OAUTH2_REDIRECT_URI`, `DEMO_SWAGGER_USERNAME`, `DEMO_SWAGGER_PASSWORD` | dev JWT 서명 키, 앱 복귀 주소, Swagger 계정 |
| `OPENAI_API_KEY`, `GEMINI_API_KEY`, `MAIL_USERNAME`, `MAIL_PASSWORD`, `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` | dev와 운영 공용 |
| `SLACK_DEPLOY_WEBHOOK_URL` | 운영 배포 결과 알림 |

## 서버에서 쓰는 명령

```bash
kubectl -n keepeat get pods,hpa
kubectl -n keepeat logs deploy/keepeat-backend -f
kubectl -n keepeat rollout history deployment/keepeat-backend
kubectl top pods -n keepeat
kubectl -n keepeat exec deploy/redis -- redis-cli --scan --pattern 'rate-limit:*'
```

## DB 백업과 복구

- 백업 위치: 서버 `/var/backups/keepeat/`, 14일 보관
- 수동 백업: `kubectl -n keepeat create job --from=cronjob/db-backup db-backup-manual`
- 복구:

```bash
sudo cat /var/backups/keepeat/<파일>.dump | kubectl -n keepeat exec -i postgres-0 -- \
  sh -c 'pg_restore -U "$POSTGRES_USER" -d "$POSTGRES_DB" --clean --if-exists --no-owner'
```

## 서버를 새로 만들 때

1. Oracle 보안 목록에서 80, 443 포트를 엽니다.
2. `infra/k8s`를 서버에 복사하고 `cluster/bootstrap.sh`를 실행합니다.
3. 배포 전용 SSH 공개키를 서버 `~/.ssh/authorized_keys`에 추가하고 시크릿을 등록합니다.
4. 도메인이 새 서버 IP를 가리키게 합니다. 인증서는 그 뒤에 발급됩니다.
5. 해당 브랜치에 머지하거나 워크플로를 수동 실행합니다.

## 주의

- DB 비밀번호는 DB를 처음 만들 때만 적용됩니다. `PROD_DB_PASSWORD`, `DEV_DB_PASSWORD`를 바꿀 때는 DB 안에서 `ALTER USER`를 먼저 실행합니다.
- DB 데이터와 백업이 모두 그 서버 디스크에 있습니다. 서버 디스크 장애에는 대비되지 않습니다.
- DB 볼륨은 `Retain` 정책입니다. 볼륨을 지워도 `/var/lib/rancher/k3s/storage/`의 데이터는 남습니다.
- 구글 로그인 경로(`/oauth2/authorization`, `/login/oauth2`)는 쿠키로 같은 파드에 고정합니다. 로그인 진행 상태가 파드 메모리에 있기 때문입니다. 로그인 도중 그 파드가 교체되면 로그인을 다시 시작해야 합니다.
- 앱은 Traefik이 붙인 `X-Forwarded-*` 헤더만 믿습니다(`SERVER_FORWARD_HEADERS_STRATEGY=native`). 클라이언트가 보낸 `Forwarded` 헤더로는 IP를 바꿀 수 없습니다.
- 요청 횟수 제한(`RequestRateLimiter`)은 Redis에서 모든 파드를 합쳐 셉니다. Redis 파드가 다시 뜨면 0부터 다시 세고, Redis에 연결할 수 없는 동안에는 제한 없이 통과합니다.
- `app/backend.yaml`의 `REDIS_PORT`는 지우지 않습니다. Kubernetes가 `redis` Service를 보고 `REDIS_PORT=tcp://...`를 자동으로 넣는데, 그 값이 쓰이면 앱이 뜨지 않습니다.
- 운영에서 `/swagger-ui`, `/v3/api-docs`, `/actuator/prometheus`는 외부에서 403입니다. dev는 `/actuator/prometheus`만 막습니다.
- 마스터 데이터(`db/seed`)는 `local` 프로필과 dev 서버에서만 들어갑니다. 운영 DB에는 따로 넣습니다.
- 이미지는 배포 때 워크플로 토큰으로 서버에 미리 받아 둡니다. 서버가 GHCR에서 직접 받게 하려면 패키지를 공개로 바꿉니다.
