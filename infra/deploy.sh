#!/bin/bash
set -e

REGION="ap-northeast-2"
PREFIX="/replan/prod"
ENV_FILE="/home/ubuntu/app/.env"

get_param() {
  aws ssm get-parameter --name "$1" --query "Parameter.Value" --output text --region "$REGION"
}
get_secure_param() {
  aws ssm get-parameter --name "$1" --with-decryption --query "Parameter.Value" --output text --region "$REGION"
}
get_optional_param() {
  local name="$1" value err
  err="$(mktemp)"
  if value="$(aws ssm get-parameter --name "$name" --with-decryption --query "Parameter.Value" --output text --region "$REGION" 2>"$err")"; then
    printf '%s' "$value"
  elif grep -q 'ParameterNotFound' "$err"; then
    printf ''
  else
    cat "$err" >&2; rm -f "$err"; exit 1
  fi
  rm -f "$err"
}

> "$ENV_FILE"

printf 'DB_HOST=%s\n'   "$(get_param  $PREFIX/DB_HOST)"   >> "$ENV_FILE"
printf 'DB_PORT=%s\n'   "$(get_param  $PREFIX/DB_PORT)"   >> "$ENV_FILE"
printf 'DB_NAME=%s\n'   "$(get_param  $PREFIX/DB_NAME)"   >> "$ENV_FILE"
printf 'DB_USER=%s\n'   "$(get_param  $PREFIX/DB_USER)"   >> "$ENV_FILE"
printf 'DB_PASSWORD=%s\n' "$(get_secure_param $PREFIX/DB_PASSWORD)" >> "$ENV_FILE"
printf 'JWT_SECRET=%s\n'  "$(get_secure_param $PREFIX/JWT_SECRET)"  >> "$ENV_FILE"
printf 'AWS_S3_BUCKET=%s\n' "$(get_param $PREFIX/AWS_S3_BUCKET)" >> "$ENV_FILE"
printf 'AWS_CLOUDFRONT_DOMAIN=%s\n' "$(get_param $PREFIX/AWS_CLOUDFRONT_DOMAIN)" >> "$ENV_FILE"
printf 'GOOGLE_WEB_CLIENT_ID=%s\n' "$(get_secure_param $PREFIX/GOOGLE_WEB_CLIENT_ID)" >> "$ENV_FILE"
printf 'GOOGLE_IOS_CLIENT_ID=%s\n' "$(get_optional_param $PREFIX/GOOGLE_IOS_CLIENT_ID)" >> "$ENV_FILE"
printf 'REDIS_HOST=%s\n' "$(get_param $PREFIX/REDIS_HOST)" >> "$ENV_FILE"
printf 'REDIS_PORT=%s\n' "$(get_param $PREFIX/REDIS_PORT)" >> "$ENV_FILE"
printf 'GEMINI_API_KEY=%s\n' "$(get_secure_param $PREFIX/GEMINI_API_KEY)" >> "$ENV_FILE"
printf 'APPLE_CLIENT_IDS=%s\n' "$(get_param $PREFIX/APPLE_CLIENT_IDS)" >> "$ENV_FILE"
printf 'APPLE_TEAM_ID=%s\n' "$(get_param $PREFIX/APPLE_TEAM_ID)" >> "$ENV_FILE"
printf 'APPLE_KEY_ID=%s\n' "$(get_param $PREFIX/APPLE_KEY_ID)" >> "$ENV_FILE"

APPLE_PRIVATE_KEY="$(get_secure_param $PREFIX/APPLE_PRIVATE_KEY)"
if [ -z "$APPLE_PRIVATE_KEY" ]; then
  echo "APPLE_PRIVATE_KEY 조회 실패 — 배포 중단" >&2
  exit 1
fi
printf 'APPLE_PRIVATE_KEY=%s\n' "$APPLE_PRIVATE_KEY" >> "$ENV_FILE"

FIREBASE_SERVICE_ACCOUNT_JSON="$(get_secure_param $PREFIX/FIREBASE_SERVICE_ACCOUNT_JSON)"
if [ -z "$FIREBASE_SERVICE_ACCOUNT_JSON" ]; then
  echo "FIREBASE_SERVICE_ACCOUNT_JSON 조회 실패 — 배포 중단" >&2
  exit 1
fi
printf 'FIREBASE_SERVICE_ACCOUNT_JSON=%s\n' "$FIREBASE_SERVICE_ACCOUNT_JSON" >> "$ENV_FILE"

echo "SPRING_PROFILES_ACTIVE=prod" >> "$ENV_FILE"
printf 'AWS_REGION=%s\n' "$REGION" >> "$ENV_FILE"
# Let's Encrypt 계정 연락처 메일 (nginx 컨테이너의 certbot이 사용). 공개 레포라 값은 SSM에 둔다.
printf 'ALERT_EMAIL=%s\n' "$(get_param $PREFIX/ALERT_EMAIL)" >> "$ENV_FILE"

# ── 이미지 pull & 기동 ──
aws ecr get-login-password --region "$REGION" | \
  docker login --username AWS --password-stdin 222388410979.dkr.ecr.ap-northeast-2.amazonaws.com

export ECR_IMAGE="222388410979.dkr.ecr.ap-northeast-2.amazonaws.com/replan-backend:${1:-latest}"

cd /home/ubuntu/app
docker compose pull backend
docker compose up -d

rm -f "$ENV_FILE"
docker image prune -f