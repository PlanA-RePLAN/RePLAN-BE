# 운영 서버 설정 파일

운영 서버(EC2 `replan-app`)의 `/home/ubuntu/app` 폴더에 들어 있는 파일을 그대로 옮겨 둔 곳입니다.
서버에서 이 파일을 고쳤다면 여기도 같이 고치고, 여기서 고쳤다면 서버에도 같은 내용을 반영해야 합니다.
GitHub Actions 배포는 백엔드 이미지만 새로 올리고 이 파일들은 서버에 복사하지 않습니다.

| 레포 경로 | 서버 경로 | 하는 일 |
|-----------|-----------|---------|
| `infra/docker-compose.yml` | `/home/ubuntu/app/docker-compose.yml` | 백엔드, PostgreSQL, Redis, nginx 컨테이너 구성 |
| `infra/deploy.sh` | `/home/ubuntu/app/deploy.sh` | 배포 때 SSM에서 환경 변수를 읽어 `.env`를 만들고 컨테이너를 다시 띄움 |
| `infra/nginx/user_conf.d/replan.conf` | `/home/ubuntu/app/nginx/user_conf.d/replan.conf` | HTTPS 설정 |

## 배포 흐름

1. `main`에 머지되면 `build-and-deploy` 워크플로가 이미지를 빌드해 ECR에 올립니다.
2. 워크플로가 Session Manager로 서버에서 `./deploy.sh <커밋 해시>`를 실행합니다.
3. `deploy.sh`가 SSM 파라미터(`/replan/prod/*`)로 `.env`를 만들고 `docker compose up -d`를 실행한 뒤 `.env`를 지웁니다.

`deploy.sh`가 읽는 SSM 파라미터 가운데 `ALERT_EMAIL`은 Let's Encrypt 계정에 등록하는 연락처 메일입니다. Let's Encrypt는 2025년 6월부터 만료 예고 메일을 보내지 않으므로, 이 값을 넣어도 자동 갱신이 실패했을 때 알림이 오지 않습니다. 만료를 미리 알려면 실제 사이트 인증서의 만료일을 따로 확인해야 합니다.

## HTTPS 인증서

nginx는 `jonasal/nginx-certbot` 이미지를 씁니다. 이 이미지는 컨테이너 안에서 Let's Encrypt 인증서를 8일마다 확인하고 만료 30일 전쯤 알아서 갱신합니다.

`replan.conf`에는 **443 포트 설정만** 둡니다. 80 포트는 이미지에 들어 있는 기본 설정(`redirector.conf`)이 맡아서, 인증서 갱신용 확인 파일에 응답하고 나머지 요청은 HTTPS로 넘깁니다.
`replan.conf`에 80 포트 서버를 따로 만들면 기본 설정 대신 그쪽이 요청을 받아 확인 파일을 찾지 못하고 갱신이 실패합니다. 2026년 11월 12일 인증서 만료는 이 때문이었습니다.

인증서 상태와 수동 갱신은 서버에서 아래 명령으로 합니다.

```bash
# 인증서 만료일 확인
docker exec app-nginx-1 openssl x509 -noout -enddate -in /etc/letsencrypt/live/plana-replan.site/cert.pem

# 지금 바로 갱신 시도 (만료 30일 이내일 때만 실제로 갱신됨)
docker kill --signal=HUP app-nginx-1
```

## 서버에 반영하기

```bash
# nginx 설정을 바꾼 뒤: 문법 확인 후 다시 읽기
docker exec app-nginx-1 nginx -t && docker exec app-nginx-1 nginx -s reload

# docker-compose.yml을 바꾼 뒤: 컨테이너 다시 만들기 (deploy.sh가 .env를 만들어야 하므로 배포 스크립트로 실행)
cd /home/ubuntu/app && ./deploy.sh <이미지 태그>
```
