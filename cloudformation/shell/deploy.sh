#!/usr/bin/env bash
set -euo pipefail

# 使い方チェック
if [ $# -lt 3 ]; then
  echo "Usage: AWS_PROFILE=<profile> $0 <site> <env> <stack> [region]"
  echo "Note:  Uses the 'default' profile if AWS_PROFILE is omitted."
  echo "Example: AWS_PROFILE=satsuki $0 satsuki prd vpc"
  echo "Example: $0 satsuki prd acm us-east-1"
  exit 1
fi

SITE="$1"
ENV="$2"
STACK="$3"
REGION="${4:-ap-northeast-1}" # 第4引数がなければデフォルトで東京リージョン

STACK_NAME="${SITE}-${ENV}-${STACK}"
TEMPLATE_FILE="templates/${STACK}.yaml"
SITE_PARAM_FILE="parameters/${SITE}/${ENV}/site.json"
STACK_PARAM_FILE="parameters/${SITE}/${ENV}/${STACK}.json"

#echo $STACK_NAME;
#ls -l $TEMPLATE_FILE $SITE_PARAM_FILE $STACK_PARAM_FILE; exit

# 必須ファイルの存在チェック
for file in "$TEMPLATE_FILE" "$SITE_PARAM_FILE"; do
  if [ ! -f "$file" ]; then
    echo "Error: File not found -> $file" >&2
    exit 1
  fi
done

# 終了時に一時ファイルを確実に削除する設定
TMP_PARAM_FILE=$(mktemp /tmp/cfn-params.XXXXXX.json)
trap 'rm -f "$TMP_PARAM_FILE"' EXIT

# テンプレートの構文チェック（デプロイ前にローカルで弾く）
echo "Validating template: ${TEMPLATE_FILE}..."
aws cloudformation validate-template \
  --profile satsuki \
  --template-body "file://${TEMPLATE_FILE}" \
  --region "$REGION" > /dev/null

# パラメータのマージ（個別ファイルがあればマージ、なければ site.json のみ使用）
if [ -f "$STACK_PARAM_FILE" ]; then
  echo "Merging ${SITE_PARAM_FILE} and ${STACK_PARAM_FILE}..."
  jq -s '.[0] * .[1] | to_entries | map({ParameterKey: .key, ParameterValue: (.value | tostring)})' \
    "$SITE_PARAM_FILE" "$STACK_PARAM_FILE" > "$TMP_PARAM_FILE"
else
  echo "Using ${SITE_PARAM_FILE} only (no ${STACK_PARAM_FILE} found)..."
  jq 'to_entries | map({ParameterKey: .key, ParameterValue: (.value | tostring)})' \
    "$SITE_PARAM_FILE" > "$TMP_PARAM_FILE"
fi
# cat "$TMP_PARAM_FILE"; exit

# デプロイ実行
# --parameter-overrides "file://${TMP_PARAM_FILE}" \
# update-stack
# --template-body "file://${TEMPLATE_FILE}" \
# --parameters "file://${TMP_PARAM_FILE}" \
echo "Deploying stack: ${STACK_NAME} (Region: ${REGION})..."
aws cloudformation deploy \
  --profile satsuki \
  --stack-name "$STACK_NAME" \
  --template-file "${TEMPLATE_FILE}" \
  --parameter-overrides "file://${TMP_PARAM_FILE}" \
  --capabilities CAPABILITY_NAMED_IAM \
  --region "$REGION"

echo "Successfully deployed: ${STACK_NAME}"

