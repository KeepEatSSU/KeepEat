# 운영 서버 (K3s)

운영 API(`https://api.keep3at.cloud`)는 Oracle Cloud 서버 한 대의 K3s에서 실행합니다.
데모 서버(`dev` 브랜치, Docker Compose)와는 구성이 다릅니다.

## 구성

| 경로 | 내용 |
| --- | --- |
| `cluster/bootstrap.sh` | 서버 최초 1회 설정. 방화벽 규칙, K3s, cert-manager, 인증서 발급자 |
| `cluster/traefik-config.yaml` | 실제 클라이언트 IP를 앱까지 전달 |
| `cluster/cluster-issuer.yaml` | Let's Encrypt 인증서 발급자 |
| `app/backend.yaml` | 앱 Deployment(롤링 교체), Service, HPA(2~4개, CPU 70%) |
| `app/postgres.yaml` | PostgreSQL 18 StatefulSet, 디스크 10Gi |
| `app/ingress.yaml` | HTTPS 인그레스, HTTP→HTTPS 전환, 외부 차단 경로 |
| `app/db-backup.yaml` | 매일 03:30(KST) DB 백업 CronJob |
| `deploy.sh` | 서버에서 실행하는 배포 스크립트 |

## 배포 흐름

1. `main`에 머지하면 `.github/workflows/deploy.yml`이 실행됩니다.
2. 테스트 → jar → 이미지 빌드 → `ghcr.io/keepeatssu/keepeat-backend:sha-<커밋 7자리>` 푸시
3. 매니페스트와 환경변수 파일을 서버로 보내고 `deploy.sh`를 실행합니다.
4. 새 파드가 준비된 뒤에 기존 파드를 종료합니다. 새 버전이 준비되지 않으면 이전 버전으로 되돌리고 실패로 끝납니다.

PR에서는 이미지 빌드만 확인하고 올리지 않습니다.

## 롤백

- GitHub Actions → `Deploy Prod to Oracle` → Run workflow(`main`) → `image_tag`에 이전 태그 입력
- 서버에서 직전 버전으로: `kubectl -n keepeat rollout undo deployment/keepeat-backend`

DB 마이그레이션은 되돌리지 않습니다. 이전 버전이 현재 스키마에서 동작하는지 먼저 확인합니다.

## GitHub 시크릿

| 이름 | 용도 |
| --- | --- |
| `PROD_HOST`, `PROD_SSH_USER`, `PROD_SSH_KEY`, `PROD_SSH_KNOWN_HOSTS` | 서버 접속(배포 전용 키, 서버 호스트 키) |
| `PROD_DB_NAME`, `PROD_DB_USER`, `PROD_DB_PASSWORD` | 운영 DB |
| `JWT_SECRET_KEY` | 운영 JWT 서명 키 |
| `PROD_GOOGLE_CLIENT_ID`, `PROD_GOOGLE_CLIENT_SECRET` | 운영 전용 구글 OAuth 클라이언트. 없으면 `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` 사용 |
| `OPENAI_API_KEY`, `GEMINI_API_KEY`, `MAIL_USERNAME`, `MAIL_PASSWORD` | 데모와 공용 |
| `SLACK_DEPLOY_WEBHOOK_URL` | 배포 결과 알림 |

## 서버에서 쓰는 명령

```bash
kubectl -n keepeat get pods,hpa
kubectl -n keepeat logs deploy/keepeat-backend -f
kubectl -n keepeat rollout history deployment/keepeat-backend
kubectl top pods -n keepeat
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
4. `main`에 머지하거나 워크플로를 수동 실행합니다.

## 주의

- DB 비밀번호는 DB를 처음 만들 때만 적용됩니다. `PROD_DB_PASSWORD`를 바꿀 때는 DB 안에서 `ALTER USER`를 먼저 실행합니다.
- DB 데이터와 백업이 모두 이 서버 디스크에 있습니다. 서버 디스크 장애에는 대비되지 않습니다.
- DB 볼륨은 `Retain` 정책입니다. 볼륨을 지워도 `/var/lib/rancher/k3s/storage/`의 데이터는 남습니다.
- 구글 로그인 경로(`/oauth2/authorization`, `/login/oauth2`)는 쿠키로 같은 파드에 고정합니다. 로그인 진행 상태가 파드 메모리에 있기 때문입니다. 로그인 도중 그 파드가 교체되면 로그인을 다시 시작해야 합니다.
- 앱은 Traefik이 붙인 `X-Forwarded-*` 헤더만 믿습니다(`SERVER_FORWARD_HEADERS_STRATEGY=native`). 클라이언트가 보낸 `Forwarded` 헤더로는 IP를 바꿀 수 없습니다.
- 요청 횟수 제한(`RequestRateLimiter`)은 파드별로 따로 셉니다.
- `/swagger-ui`, `/v3/api-docs`, `/actuator/prometheus`는 외부에서 403입니다.
- 마스터 데이터(`db/seed`)는 `local` 프로필에서만 들어갑니다. 운영 DB에는 따로 넣습니다.
- 이미지는 배포 때 워크플로 토큰으로 서버에 미리 받아 둡니다. 서버가 GHCR에서 직접 받게 하려면 패키지를 공개로 바꿉니다.
