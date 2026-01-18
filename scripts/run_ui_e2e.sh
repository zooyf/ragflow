#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

HEADLESS="false"
UI_BASE_URL="http://127.0.0.1:8000"
API_BASE_URL="http://127.0.0.1:9380"

EMAIL="mineru_test_20260118@example.com"
PASSWORD="Test@123456"
PDF_PATH="/Users/jasonyu/Documents/shared/Local/ragflow 客户/知识产权部-知识库素材收集/4-友商专利分析报告/【专利情报】国内IVD行业新增授权专利公开情况-20250515.pdf"
QUESTION="一种封闭式核酸检测耗材及检测方法，只返回内容里的图片"

usage() {
  cat <<'USAGE'
用法：
  bash scripts/run_ui_e2e.sh [--headless[=true|false]] [--ui-base-url=URL] [--api-base-url=URL] [--email=EMAIL] [--password=PASS] [--pdf-path=PATH] [--question=TEXT]

示例（有头运行，方便看到效果）：
  bash scripts/run_ui_e2e.sh --headless=false

示例（无头运行）：
  bash scripts/run_ui_e2e.sh --headless

说明：
  - 默认：--headless=false（有头）
  - 需要本地服务已启动：RAGFlow(9380)、MinerU(8886)、Xinference(9997)
USAGE
}

for arg in "$@"; do
  case "$arg" in
    -h|--help)
      usage
      exit 0
      ;;
    --headless)
      HEADLESS="true"
      ;;
    --headless=*)
      HEADLESS="${arg#*=}"
      ;;
    --ui-base-url=*)
      UI_BASE_URL="${arg#*=}"
      ;;
    --api-base-url=*)
      API_BASE_URL="${arg#*=}"
      ;;
    --email=*)
      EMAIL="${arg#*=}"
      ;;
    --password=*)
      PASSWORD="${arg#*=}"
      ;;
    --pdf-path=*)
      PDF_PATH="${arg#*=}"
      ;;
    --question=*)
      QUESTION="${arg#*=}"
      ;;
    *)
      echo "未知参数：$arg" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ ! -f "$PDF_PATH" ]]; then
  echo "PDF 不存在：$PDF_PATH" >&2
  exit 1
fi

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || { echo "缺少命令：$1" >&2; exit 1; }
}

need_cmd uv
need_cmd curl
need_cmd rg
need_cmd npm

echo "[1/5] 检查前端依赖（web/）"
if [[ ! -d "web/node_modules" ]]; then
  (cd web && npm ci)
fi

echo "[2/5] 安装 Playwright 浏览器（如已安装会跳过）"
(cd web && npx playwright install chromium)

echo "[3/5] 后端 API e2e：登录、建库、上传、解析、创建聊天应用"

export PYTHONPATH="$ROOT_DIR"

ENC_PASS="$(PYTHONPATH="$ROOT_DIR" uv run python -m api.utils.crypt "$PASSWORD" | head -n1)"
export EMAIL ENC_PASS
LOGIN_PAYLOAD="$(PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json, os
print(json.dumps({"email": os.environ["EMAIL"], "password": os.environ["ENC_PASS"]}, ensure_ascii=False))
PY
)"

curl -s -D /tmp/ragflow_login.headers -o /tmp/ragflow_login.json \
  -H 'Content-Type: application/json' \
  -X POST "$API_BASE_URL/v1/user/login" \
  -d "$LOGIN_PAYLOAD"

AUTH="$(rg -i '^Authorization:' /tmp/ragflow_login.headers | head -n1 | awk '{print $2}' | tr -d '\r')"
if [[ -z "$AUTH" ]]; then
  echo "登录失败，响应如下：" >&2
  cat /tmp/ragflow_login.json >&2
  exit 1
fi

ACCESS_TOKEN="$(PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json
obj = json.load(open("/tmp/ragflow_login.json"))
print((obj.get("data") or {}).get("access_token", ""))
PY
)"

USER_INFO="$(PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json
obj = json.load(open("/tmp/ragflow_login.json"))
data = obj.get("data") or {}
user_info = {
  "avatar": data.get("avatar"),
  "name": data.get("nickname"),
  "email": data.get("email"),
}
print(json.dumps(user_info, ensure_ascii=False))
PY
)"

KB_NAME="e2e-mineru-ui-$(date +%Y%m%d-%H%M%S)"
export KB_NAME
KB_PAYLOAD="$(PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json, os
payload = {
  "name": os.environ["KB_NAME"],
  "parser_id": "naive",
  "parser_config": {
    "layout_recognize": "mineru-from-env-1@MinerU",
    "chunk_token_num": 512,
    "image_context_size": 256,
    "table_context_size": 256,
    "mineru_parse_method": "auto",
    "mineru_lang": "Chinese",
    "mineru_formula_enable": True,
    "mineru_table_enable": True
  }
}
print(json.dumps(payload, ensure_ascii=False))
PY
)"

curl -s -H "Authorization: $AUTH" -H 'Content-Type: application/json' \
  -X POST "$API_BASE_URL/v1/kb/create" \
  -d "$KB_PAYLOAD" > /tmp/ragflow_kb_create.json

KB_ID="$(PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json
print(json.load(open("/tmp/ragflow_kb_create.json"))["data"]["kb_id"])
PY
)"

curl -s -H "Authorization: $AUTH" \
  -F "kb_id=$KB_ID" \
  -F "file=@$PDF_PATH" \
  "$API_BASE_URL/v1/document/upload" > /tmp/ragflow_doc_upload.json

DOC_ID="$(PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json
print(json.load(open("/tmp/ragflow_doc_upload.json"))["data"][0]["id"])
PY
)"

export DOC_ID
RUN_PAYLOAD="$(PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json, os
print(json.dumps({"doc_ids": [os.environ["DOC_ID"]], "run": 1, "delete": True, "apply_kb": True}))
PY
)"

curl -s -H "Authorization: $AUTH" -H 'Content-Type: application/json' \
  -X POST "$API_BASE_URL/v1/document/run" \
  -d "$RUN_PAYLOAD" > /tmp/ragflow_doc_run.json

echo "等待解析完成（可能需要几分钟）..."
export KB_ID
for i in $(seq 1 80); do
  curl -s -H "Authorization: $AUTH" -H 'Content-Type: application/json' \
    -X POST "$API_BASE_URL/v1/document/list?kb_id=$KB_ID" \
    -d '{}' > /tmp/ragflow_doc_list.json

  RES="$(PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json, os
obj = json.load(open("/tmp/ragflow_doc_list.json"))
items = obj.get("data", {}).get("docs", []) if isinstance(obj.get("data"), dict) else obj.get("data", [])
doc_id = os.environ["DOC_ID"]
match = next((d for d in items if d.get("id") == doc_id), None)
if not match:
  print("NOT_FOUND")
else:
  print(f'run={match.get("run")} progress={match.get("progress")} chunk_num={match.get("chunk_num")}')
PY
)"
  echo "[$i] $RES"
  echo "$RES" | rg -q 'run=3' && break
  echo "$RES" | rg -q 'run=4' && { echo "解析失败" >&2; exit 1; }
  sleep 5
done

DIALOG_NAME="e2e-chat-ui-$(date +%Y%m%d-%H%M%S)"
export KB_ID DIALOG_NAME
DIALOG_PAYLOAD="$(PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json, os
payload = {
  "name": os.environ["DIALOG_NAME"],
  "kb_ids": [os.environ["KB_ID"]],
  "prompt_config": {
    "empty_response": "",
    "prologue": "",
    "quote": True,
    "keyword": False,
    "tts": False,
    "system": "{knowledge}",
    "refine_multiturn": False,
    "use_kg": False,
    "reasoning": False,
    "parameters": [{"key": "knowledge", "optional": False}],
    "toc_enhance": False,
    "cross_languages": []
  },
  "top_n": 8,
  "top_k": 1024,
  "similarity_threshold": 0.1,
  "vector_similarity_weight": 0.3
}
print(json.dumps(payload, ensure_ascii=False))
PY
)"

curl -s -H "Authorization: $AUTH" -H 'Content-Type: application/json' \
  -X POST "$API_BASE_URL/v1/dialog/set" \
  -d "$DIALOG_PAYLOAD" > /tmp/ragflow_dialog_set.json

DIALOG_ID="$(PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json
print(json.load(open("/tmp/ragflow_dialog_set.json"))["data"]["id"])
PY
)"

echo "[4/5] 运行 Playwright UI e2e (HEADLESS=${HEADLESS})"
export UI_BASE_URL
export E2E_HEADLESS="$HEADLESS"
export E2E_EMAIL="$EMAIL"
export E2E_PASSWORD="$PASSWORD"
export E2E_AUTHORIZATION="$AUTH"
export E2E_TOKEN="$ACCESS_TOKEN"
export E2E_USER_INFO="$USER_INFO"
export E2E_DIALOG_ID="$DIALOG_ID"
export E2E_QUESTION="$QUESTION"

(cd web && npm run e2e:ui)

echo "[5/5] 完成"
echo "KB_NAME=$KB_NAME"
echo "KB_ID=$KB_ID"
echo "DOC_ID=$DOC_ID"
echo "DIALOG_NAME=$DIALOG_NAME"
echo "DIALOG_ID=$DIALOG_ID"
