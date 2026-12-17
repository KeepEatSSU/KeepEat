# KeepEat Backend 개발 환경 세팅 가이드

본 가이드는 KeepEat 백엔드 서버의 로컬 개발 환경을 구축하기 위한 문서입니다.

## 1. 필수 사전 설치
* Git
* Docker Desktop (로컬 DB·Redis 실행용)
* IntelliJ IDEA

## 2. 프로젝트 클론 및 브랜치 설정
본 프로젝트의 개발 브랜치는 `dev`입니다. 백엔드 작업 브랜치도 `dev`에서 만들고, PR도 `dev`로 보냅니다.

```bash
# 프로젝트 클론
git clone https://github.com/KeepEatSSU/KeepEat.git
cd KeepEat

# 최신 변경사항 동기화 및 dev 브랜치 이동
git fetch origin
git switch dev
```

## 3. Java SDK 및 IDE 설정
* Java 버전: Eclipse Temurin 21.0.10
* 설정 방법 (IntelliJ):
    1. 프로젝트를 IntelliJ로 엽니다.
    2. File > Project Structure (단축키: Cmd/Ctrl + ;)로 이동합니다.
    3. Project 탭에서 SDK를 설정합니다.
    4. 목록에 없다면 Add SDK > Download JDK를 클릭하고, Version은 21, Vendor는 Eclipse Temurin을 선택하여 다운로드 및 적용합니다.

## 4. 애플리케이션 설정과 프로필

`backend/src/main/resources`의 설정 파일은 모두 저장소에서 관리합니다. 별도의
`application-local.yml` 또는 `application-prod.yml`을 만들거나 외부에서 받아 덮어쓰지
마세요.

| 설정 파일 / 프로필 | 역할 |
|---|---|
| `application.yml` | DB 연결, OAuth, 메일, JWT, 외부 API, 로깅, Actuator 등 모든 환경의 공통 설정 |
| `application-local.yml` / `local` | 로컬 개발용 설정. Flyway로 스키마와 마스터 데이터를 만든다. 활성 프로필을 지정하지 않으면 기본 적용 |
| `application-prod.yml` / `prod` | 운영용 JPA, 메일 타임아웃, 보안 쿠키 설정만 공통 설정 위에 추가 |
| `application-demo.yml` / `demo` | dev 서버용. Swagger 인증 설정 추가. DB의 SSL 연결과 프록시 헤더 설정은 이전 데모 서버 기준이라 dev 서버(K3s)에서는 환경변수로 덮어씀 |
| `application-tls.yml` / `tls` | Spring이 HTTPS를 직접 종료하던 이전 데모 서버용 TLS 설정. 현재 배포에서는 쓰지 않음 |

DB 설정은 프로필마다 별도 변수명을 사용하지 않습니다. 모든 환경에서
`DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER`, `DB_PASSWORD`를 사용하며, dev와 운영
배포 워크플로가 각각 `DEV_DB_*`, `PROD_DB_*` GitHub Secrets를 이 `DB_*` 이름으로
매핑합니다.

Redis는 요청 횟수 제한에 쓰고, 주소는 `REDIS_HOST`, `REDIS_PORT`로 정합니다. K3s 배포에서는
`infra/k8s/app/backend.yaml`에 적혀 있어 GitHub Secrets가 필요 없습니다.

### DB 마이그레이션 (Flyway)

DB 스키마는 Flyway 마이그레이션(`backend/src/main/resources/db/migration`)으로 관리합니다.

| 프로필 | 스키마 생성 | `ddl-auto` |
|---|---|---|
| `prod`, `demo` | Flyway (`baseline-on-migrate`, `baseline-version: 1`) | `validate` |
| `test` (CI) | Flyway가 빈 DB에 `V1`부터 적용 | `validate` |
| `local` | Flyway가 `V1`부터 적용한 뒤 마스터 데이터(`db/seed/V1_1__master_data.sql`)를 넣음 | `validate` |

dev 서버(K3s)는 `demo` 프로필에 `db/seed` 위치를 환경변수로 더해 `local`처럼 마스터 데이터까지 넣습니다.

- 스키마 변경은 반드시 `V{n}__설명.sql`(예: `V2__add_user_profile_image.sql`) 새 파일로만 반영합니다.
  엔티티만 바꾸고 마이그레이션을 빠뜨리면 `validate`로 인해 CI 테스트와 서버 기동이 실패합니다.
- 이미 적용된(머지된) 마이그레이션 파일은 절대 수정하지 않습니다. 체크섬이 바뀌어 기동이 실패합니다.
  잘못된 내용은 다음 버전 마이그레이션으로 고칩니다.
- `V1__init.sql`은 Flyway 도입 시점의 엔티티 기준 스키마입니다. 기존 운영·데모 DB는
  `flyway_schema_history`가 없으므로 V1을 실행하지 않고 baseline(V1 적용 완료)으로 처리되며,
  빈 DB에서는 V1이 실행됩니다.
- Flyway 도입 배포 전 확인: 운영 DB의 `pg_dump --schema-only --no-owner --no-privileges` 결과를
  `V1__init.sql`과 대조해 차이가 없음을 확인합니다. 어긋나 있으면 `validate`에서 기동이 실패하므로
  먼저 보정 마이그레이션을 준비합니다.

## 5. 로컬 환경변수와 PostgreSQL·Redis 실행

보안을 위해 실제 `.env`는 저장소에 포함하지 않습니다. 저장소 루트에서 다음과 같이
예제 파일을 복사한 뒤, 비어 있는 값을 로컬 개발용 값으로 채웁니다.

```bash
cd backend
cp .env.example .env
```

`backend/.env`는 애플리케이션과 `backend/docker-compose.yml`이 함께 사용하는
파일입니다. 로컬 JVM에서 실행할 때는 예제의 `DB_HOST=localhost`,
`DB_PORT=5433`을 유지하면 됩니다. `DB_NAME`, `DB_USER`, `DB_PASSWORD`는
PostgreSQL 컨테이너 생성 값과 Spring의 접속 값에 동일하게 전달됩니다.

로컬 DB와 Redis 서비스에는 Compose의 `local` 프로필이 지정되어 있으므로 서비스 이름까지
명시해 실행합니다.

```bash
docker compose --env-file .env --profile local config --quiet
docker compose --env-file .env --profile local up -d db redis
docker compose --env-file .env --profile local ps
```

정상적으로 실행되면 PostgreSQL은 `localhost:${DB_PORT}`(예제 기본값 `5433`)에서
접속할 수 있습니다. Redis는 `localhost:${REDIS_PORT}`(예제 기본값 `6380`)입니다. Redis를
띄우지 않아도 앱은 실행되지만 요청 횟수 제한이 적용되지 않습니다. 종료할 때는 아래 명령을
사용합니다. DB 데이터는 `keepeat-db-data` 볼륨에 유지됩니다.

```bash
docker compose --env-file .env --profile local down
```

이전 방식(`ddl-auto: create`)으로 만든 로컬 DB가 남아 있으면, 마이그레이션 이력이
없어서 Flyway가 기동을 거부합니다. 한 번만 볼륨까지 지우고 다시 띄우세요.
다음 기동 때 Flyway가 스키마와 마스터 데이터를 새로 만듭니다.

```bash
docker compose --env-file .env --profile local down -v
docker compose --env-file .env --profile local up -d db redis
```

프로필 없이 `docker compose up -d`를 실행하면 로컬 DB가 아니라 배포용 `app`
서비스가 선택됩니다. 로컬 개발에서는 위와 같이 `--profile local ... db redis`를 사용하세요.

## 6. 애플리케이션 실행

### IntelliJ에서 실행

Spring Boot는 `.env` 파일을 자동으로 읽지 않으므로 IntelliJ에서는 EnvFile
플러그인을 사용합니다.

1. IntelliJ Preferences(Settings) > Plugins에서 `EnvFile`을 설치하고 IDE를 재시작합니다.
2. Run/Debug Configurations > Edit Configurations에서 `BackendApplication` 실행 구성을 엽니다.
3. EnvFile 탭에서 `Enable EnvFile`을 체크합니다.
4. `backend/.env`를 추가합니다.
5. 활성 프로필은 비워 두거나 `local`로 지정한 뒤 실행합니다.

`application.yml`의 `spring.profiles.default`가 `local`이므로 프로필을 생략해도
로컬 설정이 적용됩니다.

### 터미널에서 실행

저장소 루트에서 다음 명령을 실행하면 `.env`를 Spring 설정으로 불러와 기본
`local` 프로필로 서버를 시작합니다.

```bash
cd backend
./gradlew bootRun --args='--spring.config.import=optional:file:.env[.properties]'
```

기동 후 상태를 확인합니다.

```bash
curl --fail http://localhost:8080/actuator/health
```

로컬 모니터링까지 실행하려면
[`backend/monitoring/README.md`](backend/monitoring/README.md)를 참고하세요.

## 7. 배포용 Compose와 프로필

`backend/docker-compose.yml`의 서비스는 용도가 다릅니다.

- `db`, `redis`: 로컬 개발용이며 `local` Compose 프로필에서만 실행됩니다.
- `app`: `app.jar`를 이미지로 만들고 `.env`를 컨테이너에 전달합니다.
  `SPRING_PROFILES_ACTIVE`가 없으면 `prod`를 사용합니다. 현재 배포 워크플로에서는 쓰지 않습니다.

dev 배포(`dev` 브랜치)와 운영 배포(`main` 브랜치)는 Compose를 쓰지 않습니다. 이미지를 GHCR에
올리고 각 Oracle 서버의 K3s에서 파드를 하나씩 교체합니다. 구성, 롤백, 백업은
[infra/k8s/README.md](infra/k8s/README.md)를 봅니다.

`docker-compose.demo.yml`과 `tls` 프로필은 Compose로 배포하던 이전 데모 서버에서 쓰던 파일입니다.

## 8. 브랜치 규칙 및 협업 가이드

백엔드 파트의 신규 작업은 항상 `dev` 브랜치를 기준으로 파생시키고, PR 대상도 `dev`입니다.

`dev`와 `main`은 GitHub 규칙으로 직접 push가 막혀 있어 PR로만 바꿀 수 있습니다.
`main`은 `dev`에서 온 PR만 머지할 수 있습니다(`.github/workflows/main-from-dev.yml` 검사).

* 기능 브랜치 생성:
  ```bash
  git switch dev
  git pull
  git switch -c feature/BE/{이슈번호}-작업할내용
  # 예: git switch -c feature/BE/12-login
  ```

* 원활한 프로젝트 진행과 일관성 있는 코드 품질을 위해 자체적인 컨벤션을 지키고자 합니다.
  자세한 규칙은 아래 노션 워크스페이스에서 확인하실 수 있습니다.
- [Git 및 코드 컨벤션 (Notion)](https://www.notion.so/git-convention-1eef5f52a1d783eda7f381b7ec9d6e08?source=copy_link)
