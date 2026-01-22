#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

HEADLESS="false"
E2E_MODE="all" # all|backend|frontend
NO_EXIT="false"
DO_PARSE="false"
UI_BASE_URL="http://127.0.0.1:8000"
API_BASE_URL="http://127.0.0.1:9380"
OUTLINED_API_BASE_URL="http://127.0.0.1:9888"
USER_SET_UI_BASE_URL="false"
USER_SET_API_BASE_URL="false"
USER_SET_OUTLINED_API_BASE_URL="false"
XINFERENCE_BASE_URL="http://127.0.0.1:9997"
USER_SET_XINFERENCE_BASE_URL="false"
AUTO_START_UI="false"
AUTO_START_BACKEND="false"
AUTO_START_OUTLINED="false"

EMAIL="mineru_test_20260118@example.com"
PASSWORD="Test@123456"
PDF_PATH="/Users/jasonyu/Documents/shared/Local/ragflow 客户/知识产权部-知识库素材收集/4-友商专利分析报告/【专利情报】国内IVD行业新增授权专利公开情况-20250515.pdf"
QUESTION="一种封闭式核酸检测耗材及检测方法，只返回内容里的图片"

KB_NAME=""
KB_ID=""
DOC_ID=""
DIALOG_NAME=""
DIALOG_ID=""

AUTH=""
ACCESS_TOKEN=""
USER_INFO=""
UI_DEV_PID=""
RAGFLOW_SERVER_PID=""
TASK_EXECUTOR_PID=""
OUTLINED_API_PID=""

usage() {
  cat <<'USAGE'
用法：
  bash scripts/run_ui_e2e.sh [--e2e=all|backend|frontend] [--parse[=true|false]] [--no-exit[=true|false]] [--headless[=true|false]] [--dialog-id=ID] [--ui-base-url=URL] [--api-base-url=URL] [--outlined-api-base-url=URL] [--xinference-base-url=URL] [--email=EMAIL] [--password=PASS] [--pdf-path=PATH] [--question=TEXT]

示例（全流程：后端解析 + 前端 UI e2e）：
  bash scripts/run_ui_e2e.sh --parse --headless=false

示例（无头运行）：
  bash scripts/run_ui_e2e.sh --parse --headless

示例（只跑后端 e2e）：
  bash scripts/run_ui_e2e.sh --parse --e2e=backend

示例（不跑解析，只跑前端 UI e2e，需要已有 dialog id）：
  bash scripts/run_ui_e2e.sh --e2e=frontend --dialog-id=<DIALOG_ID>

示例（跑完不自动退出，方便手动打开页面查看）：
  bash scripts/run_ui_e2e.sh --parse --no-exit --headless=false

说明：
  - 默认：--e2e=all（全流程：后端+前端）
  - 默认：--parse=false（不做“上传 PDF + 解析 + 校验”）
  - 默认：--headless=false（有头）
  - 使用 --no-exit 会在前端用例结束后保持浏览器不退出，便于检查页面
  - 仅在开启 --parse 时需要本地服务：MinerU(8886)、Xinference(9997，可通过 --xinference-base-url 覆盖)
  - 仅在开启 --parse 时需要 Outlined API 服务（默认 9888），或在 --headless 模式由脚本自动启动
USAGE
}

for arg in "$@"; do
  case "$arg" in
    -h|--help)
      usage
      exit 0
      ;;
    --e2e=*)
      E2E_MODE="${arg#*=}"
      ;;
    --parse)
      DO_PARSE="true"
      ;;
    --parse=*)
      DO_PARSE="${arg#*=}"
      ;;
    --headless)
      HEADLESS="true"
      ;;
    --headless=*)
      HEADLESS="${arg#*=}"
      ;;
    --no-exit)
      NO_EXIT="true"
      ;;
    --no-exit=*)
      NO_EXIT="${arg#*=}"
      ;;
    --dialog-id=*)
      DIALOG_ID="${arg#*=}"
      ;;
    --ui-base-url=*)
      UI_BASE_URL="${arg#*=}"
      USER_SET_UI_BASE_URL="true"
      ;;
    --api-base-url=*)
      API_BASE_URL="${arg#*=}"
      USER_SET_API_BASE_URL="true"
      ;;
    --outlined-api-base-url=*)
      OUTLINED_API_BASE_URL="${arg#*=}"
      USER_SET_OUTLINED_API_BASE_URL="true"
      ;;
    --xinference-base-url=*)
      XINFERENCE_BASE_URL="${arg#*=}"
      USER_SET_XINFERENCE_BASE_URL="true"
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

case "$E2E_MODE" in
  all|backend|frontend)
    ;;
  *)
    echo "未知参数：--e2e=${E2E_MODE}（仅支持 all/backend/frontend）" >&2
    usage >&2
    exit 2
    ;;
esac

is_true() {
  case "$(echo "${1:-}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')" in
    1|true|yes|y|on)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || { echo "缺少命令：$1" >&2; exit 1; }
}

need_cmd uv
need_cmd curl
need_cmd rg
if [[ "$E2E_MODE" != "backend" ]]; then
  need_cmd npm
fi

if is_true "$DO_PARSE" && [[ "$E2E_MODE" != "frontend" && ! -f "$PDF_PATH" ]]; then
  echo "PDF 不存在：$PDF_PATH" >&2
  exit 1
fi

cleanup() {
  if [[ -n "${UI_DEV_PID:-}" ]] && kill -0 "$UI_DEV_PID" >/dev/null 2>&1; then
    echo "停止前端 dev server（pid=${UI_DEV_PID}）"
    kill "$UI_DEV_PID" >/dev/null 2>&1 || true
  fi
  if [[ -n "${OUTLINED_API_PID:-}" ]] && kill -0 "$OUTLINED_API_PID" >/dev/null 2>&1; then
    echo "停止 Outlined API 服务（pid=${OUTLINED_API_PID}）"
    kill "$OUTLINED_API_PID" >/dev/null 2>&1 || true
  fi
  if [[ -n "${RAGFLOW_SERVER_PID:-}" ]] && kill -0 "$RAGFLOW_SERVER_PID" >/dev/null 2>&1; then
    echo "停止后端 ragflow_server（pid=${RAGFLOW_SERVER_PID}）"
    kill "$RAGFLOW_SERVER_PID" >/dev/null 2>&1 || true
  fi
  if [[ -n "${TASK_EXECUTOR_PID:-}" ]] && kill -0 "$TASK_EXECUTOR_PID" >/dev/null 2>&1; then
    echo "停止后端 task_executor（pid=${TASK_EXECUTOR_PID}）"
    kill "$TASK_EXECUTOR_PID" >/dev/null 2>&1 || true
  fi
}

url_port() {
  local url="$1"
  if [[ "$url" =~ :([0-9]{2,5})(/|$) ]]; then
    echo "${BASH_REMATCH[1]}"
    return 0
  fi
  return 1
}

pick_free_port() {
  uv run python - <<'PY'
import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()
PY
}

maybe_isolate_ports_for_headless() {
  # 端口隔离触发条件：
  # - headless 模式：避免与正在运行的服务冲突（CI/多 worktree 并行）
  # - --no-exit：通常用于本地手动打开页面观察，此时也避免复用已有服务导致“跑的是另一个 worktree 的后端/前端”
  if ! is_true "$HEADLESS" && ! is_true "$NO_EXIT"; then
    return 0
  fi

  # 默认使用独立端口，避免复用/冲突正在运行的服务（尤其是多 worktree 并行开发）。
  if ! is_true "$USER_SET_UI_BASE_URL"; then
    # web/.env 内固定 PORT=8000，且 Umi 会在端口冲突时自动递增找到可用端口；
    # 这里不强行改 UI_BASE_URL，启动后再从日志解析真实端口并回写 UI_BASE_URL。
    AUTO_START_UI="true"
  fi

  # 未开启 --parse 时：默认复用外部后端与 dialog_id，不自动启动后端/Outlined，也不做端口隔离
  if ! is_true "$DO_PARSE"; then
    return 0
  fi

  # frontend-only 模式需要复用外部 dialog_id，所以不自动起一套新后端
  if [[ "$E2E_MODE" != "frontend" ]] && ! is_true "$USER_SET_API_BASE_URL"; then
    local api_port
    api_port="$(pick_free_port)"
    API_BASE_URL="http://127.0.0.1:${api_port}"
    AUTO_START_BACKEND="true"
  fi

  if [[ "$E2E_MODE" != "frontend" ]] && ! is_true "$USER_SET_OUTLINED_API_BASE_URL"; then
    local outlined_port
    outlined_port="$(pick_free_port)"
    OUTLINED_API_BASE_URL="http://127.0.0.1:${outlined_port}"
    AUTO_START_OUTLINED="true"
  fi
}

start_outlined_api_service() {
  if ! is_true "$DO_PARSE"; then
    return 0
  fi

  if [[ "$E2E_MODE" == "frontend" ]]; then
    return 0
  fi

  local health_url="${OUTLINED_API_BASE_URL%/}/health"
  if ! is_true "$AUTO_START_OUTLINED"; then
    if curl -fsS --max-time 2 "$health_url" >/dev/null 2>&1; then
      echo "[Outlined] API 服务已在运行：$OUTLINED_API_BASE_URL"
      return 0
    fi
  fi

  local outlined_port
  outlined_port="$(url_port "$OUTLINED_API_BASE_URL" || true)"
  if [[ -z "$outlined_port" ]]; then
    echo "[Outlined] 无法从 OUTLINED_API_BASE_URL 解析端口：$OUTLINED_API_BASE_URL" >&2
    exit 2
  fi

  mkdir -p "$ROOT_DIR/logs"
  local outlined_log="$ROOT_DIR/logs/outlined_api_service_${outlined_port}.log"

  local mineru_api="${MINERU_APISERVER:-http://127.0.0.1:8886}"
  echo "[Outlined] 启动 Outlined API 服务（port=${outlined_port}，mineru=${mineru_api}）"

  (MINERU_APISERVER="$mineru_api" OUTLINED_API_PORT="$outlined_port" uv run python -m outlined_api_service.server >"$outlined_log" 2>&1 & echo $! > /tmp/outlined_api_service.pid)
  OUTLINED_API_PID="$(cat /tmp/outlined_api_service.pid)"
  trap cleanup EXIT

  local outlined_ready_max_wait="${OUTLINED_READY_MAX_WAIT_SECONDS:-180}"
  if ! [[ "$outlined_ready_max_wait" =~ ^[0-9]+$ ]]; then
    outlined_ready_max_wait="180"
  fi

  for _ in $(seq 1 "$outlined_ready_max_wait"); do
    if curl -fsS --max-time 2 "$health_url" >/dev/null 2>&1; then
      echo "[Outlined] API 服务已就绪：${OUTLINED_API_BASE_URL}（pid=${OUTLINED_API_PID}，日志：${outlined_log}）"
      return 0
    fi
    sleep 1
  done

  echo "[Outlined] API 服务启动超时（>${outlined_ready_max_wait}s，日志：${outlined_log}）" >&2
  tail -n 80 "$outlined_log" >&2 || true
  exit 1
}

start_backend_service() {
  start_outlined_api_service
  if ! is_true "$AUTO_START_BACKEND"; then
    return 0
  fi

  local api_port
  api_port="$(url_port "$API_BASE_URL" || true)"
  if [[ -z "$api_port" ]]; then
    echo "[后端] 无法从 API_BASE_URL 解析端口：$API_BASE_URL" >&2
    exit 2
  fi

  mkdir -p "$ROOT_DIR/logs"
  local server_log="$ROOT_DIR/logs/ragflow_server_${api_port}.log"
  local task_log="$ROOT_DIR/logs/task_executor_${api_port}.log"
  local queue_name="rag_flow_svr_queue_e2e_${api_port}"

  echo "[后端] 启动 ragflow_server + task_executor（port=${api_port}，queue=${queue_name}）"
  export PYTHONPATH="$ROOT_DIR"

  (RAGFLOW_HTTP_PORT="$api_port" RAGFLOW_SVR_QUEUE_NAME="$queue_name" RAGFLOW_OUTLINED_API_BASE_URL="$OUTLINED_API_BASE_URL" uv run python rag/svr/task_executor.py 0 >"$task_log" 2>&1 & echo $! > /tmp/ragflow_task_executor.pid)
  TASK_EXECUTOR_PID="$(cat /tmp/ragflow_task_executor.pid)"

  (RAGFLOW_HTTP_PORT="$api_port" RAGFLOW_SVR_QUEUE_NAME="$queue_name" RAGFLOW_OUTLINED_API_BASE_URL="$OUTLINED_API_BASE_URL" uv run python api/ragflow_server.py >"$server_log" 2>&1 & echo $! > /tmp/ragflow_server.pid)
  RAGFLOW_SERVER_PID="$(cat /tmp/ragflow_server.pid)"

  trap cleanup EXIT

  for _ in $(seq 1 180); do
    if curl -s --max-time 2 "$API_BASE_URL" >/dev/null 2>&1; then
      echo "[后端] ragflow_server 已就绪：${API_BASE_URL}（pid=${RAGFLOW_SERVER_PID}，日志：${server_log}）"
      return 0
    fi
    sleep 1
  done

  echo "[后端] ragflow_server 启动超时（日志：${server_log}）" >&2
  tail -n 80 "$server_log" >&2 || true
  exit 1
}

api_login_only() {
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
}

api_login() {
  start_backend_service
  api_login_only
}

ensure_xinference_embedding() {
  if [[ "$E2E_MODE" == "frontend" ]]; then
    return 0
  fi

  local xinference_base="${XINFERENCE_BASE_URL%/}"
  local models_url="${xinference_base}/v1/models"
  local embeddings_url="${xinference_base}/v1/embeddings"

  echo "[后端] 检查 Xinference embedding（${models_url}）"
  if ! curl -fsS --max-time 5 "$models_url" -o /tmp/xinference_models.json; then
    echo "[后端] 无法访问 Xinference：$models_url" >&2
    echo "[后端] 请确认 Xinference 已启动（默认端口 9997），或用 --xinference-base-url 指定" >&2
    exit 1
  fi

  XINFERENCE_EMBD_MODEL="$(PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json
obj = json.load(open("/tmp/xinference_models.json"))
data = obj.get("data") or []
emb = [m for m in data if (m.get("model_type") or "").lower() == "embedding"]
pref = next((m for m in emb if (m.get("id") or "") == "bge-m3"), None)
m = pref or (emb[0] if emb else None)
print((m.get("id") if m else "") or "")
PY
)"
  if [[ -z "${XINFERENCE_EMBD_MODEL:-}" ]]; then
    echo "[后端] Xinference /v1/models 未返回 embedding 模型，无法继续" >&2
    exit 1
  fi
  export XINFERENCE_EMBD_MODEL

  echo "[后端] 选用 embedding 模型：${XINFERENCE_EMBD_MODEL}@Xinference"

  # 通过后端 API 写入租户 LLM 配置（确保 base_url 指向当前可用的 Xinference）
  SET_XINFERENCE_PAYLOAD="$(PYTHONPATH="$ROOT_DIR" uv run python - <<PY
import json
payload = {"llm_factory": "Xinference", "api_key": "x", "base_url": "${xinference_base}"}
print(json.dumps(payload, ensure_ascii=False))
PY
)"
  curl -s -H "Authorization: $AUTH" -H 'Content-Type: application/json' \
    -X POST "$API_BASE_URL/v1/llm/set_api_key" \
    -d "$SET_XINFERENCE_PAYLOAD" > /tmp/ragflow_llm_set_xinference.json

  PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json
obj = json.load(open("/tmp/ragflow_llm_set_xinference.json"))
code = int(obj.get("code") or 0)
if code != 0:
    raise SystemExit(obj.get("message") or "设置 Xinference LLM 配置失败")
PY

  # 设置租户默认 embedding（避免 kb/doc 默认 embd_id 为空导致绑定失败）
  curl -s -H "Authorization: $AUTH" "$API_BASE_URL/v1/user/tenant_info" > /tmp/ragflow_tenant_info.json
  TENANT_UPDATE_PAYLOAD="$(PYTHONPATH="$ROOT_DIR" uv run python - <<PY
import json
obj = json.load(open("/tmp/ragflow_tenant_info.json"))
data = obj.get("data") or {}
payload = {
  "tenant_id": data.get("tenant_id") or "",
  "llm_id": data.get("llm_id") or "",
  "embd_id": "${XINFERENCE_EMBD_MODEL}@Xinference",
  "asr_id": data.get("asr_id") or "",
  "img2txt_id": data.get("img2txt_id") or "",
}
print(json.dumps(payload, ensure_ascii=False))
PY
)"
  curl -s -H "Authorization: $AUTH" -H 'Content-Type: application/json' \
    -X POST "$API_BASE_URL/v1/user/set_tenant_info" \
    -d "$TENANT_UPDATE_PAYLOAD" > /tmp/ragflow_set_tenant_info.json

  PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json
obj = json.load(open("/tmp/ragflow_set_tenant_info.json"))
code = int(obj.get("code") or 0)
if code != 0:
    raise SystemExit(obj.get("message") or "设置租户默认 embedding 失败")
PY

  # 预热 embedding：避免模型尚未加载时 /v1/embeddings 长时间 503，导致解析阶段卡住并最终超时
  echo "[后端] 预热 Xinference embedding（${XINFERENCE_EMBD_MODEL}@Xinference）"
  local warmup_max_wait="${XINFERENCE_EMBED_MAX_WAIT_SECONDS:-600}"
  if ! [[ "$warmup_max_wait" =~ ^[0-9]+$ ]]; then
    warmup_max_wait="600"
  fi
  local warmup_start_ts
  warmup_start_ts="$(date +%s)"
  local warmup_attempt=0
  while true; do
    warmup_attempt=$((warmup_attempt + 1))
    WARMUP_PAYLOAD="{\"model\":\"${XINFERENCE_EMBD_MODEL}\",\"input\":[\"ok\"]}"

    http_code="$(
      curl -sS -o /tmp/xinference_embed_warmup.json -w "%{http_code}" \
        -H "Content-Type: application/json" \
        -H "Authorization: Bearer x" \
        -X POST "$embeddings_url" \
        -d "$WARMUP_PAYLOAD" || true
    )"

    if [[ "$http_code" == "200" ]]; then
      if PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json, sys
obj = json.load(open("/tmp/xinference_embed_warmup.json"))
data = obj.get("data") or []
if not isinstance(data, list) or not data:
    sys.exit(1)
emb = (data[0] or {}).get("embedding")
if not isinstance(emb, list) or not emb:
    sys.exit(1)
print(f"[后端] Xinference embedding 维度：{len(emb)}")
PY
      then
        echo "[后端] Xinference embedding 已就绪"
        break
      fi
    fi

    now_ts="$(date +%s)"
    elapsed="$((now_ts - warmup_start_ts))"
    if [[ "$elapsed" -ge "$warmup_max_wait" ]]; then
      echo "[后端] 预热 Xinference embedding 超时（${warmup_max_wait}s），最后一次 http=${http_code}，响应如下：" >&2
      cat /tmp/xinference_embed_warmup.json >&2 || true
      exit 1
    fi

    delay="$warmup_attempt"
    if [[ "$delay" -gt 10 ]]; then
      delay="10"
    fi
    echo "[后端] Xinference embedding 尚未就绪（http=${http_code:-}），${delay}s 后重试（${elapsed}/${warmup_max_wait}s）"
    sleep "$delay"
  done
}

ensure_frontend_deps() {
  echo "[前端] 检查依赖（web/）"
  if [[ ! -d "web/node_modules" ]]; then
    (cd web && npm ci)
  fi
}

ensure_playwright() {
  echo "[前端] 安装 Playwright 浏览器（如已安装会跳过）"
  (cd web && npx playwright install chromium)
}

start_ui_dev_server() {
  if ! is_true "$AUTO_START_UI"; then
    if curl -fsS --max-time 2 "$UI_BASE_URL" >/dev/null 2>&1; then
      echo "[前端] dev server 已在运行：$UI_BASE_URL"
      return 0
    fi
  fi

  mkdir -p "$ROOT_DIR/logs"
  local ui_log="$ROOT_DIR/logs/ui_dev_server.log"

  local api_target="$API_BASE_URL"
  if [[ "$api_target" != */ ]]; then
    api_target="${api_target}/"
  fi

  echo "[前端] 启动 dev server：$UI_BASE_URL"
  # 不使用 nohup：否则 stdin 会被重定向为 /dev/null，Tailwind 的 --watch 会因 stdin 结束而立刻退出，导致样式丢失（页面看起来“空白/错乱”）
  (cd web && RAGFLOW_API_BASE_URL="$api_target" RAGFLOW_E2E=1 npm run dev >"$ui_log" 2>&1 & echo $! > /tmp/ragflow_ui_dev.pid)
  UI_DEV_PID="$(cat /tmp/ragflow_ui_dev.pid)"
  trap cleanup EXIT

  local detected_url=""
  for _ in $(seq 1 120); do
    if [[ -z "$detected_url" && -f "$ui_log" ]]; then
      detected_url="$(rg -a -o "http://localhost:[0-9]{2,5}" "$ui_log" | head -n 1 || true)"
      if [[ -n "$detected_url" ]]; then
        UI_BASE_URL="${detected_url/localhost/127.0.0.1}"
        echo "[前端] 解析到 dev server 地址：$UI_BASE_URL"
      fi
    fi

    # AUTO_START_UI=true 时，确保等待的是“本次启动的 dev server”，避免误用已在运行的实例（其 proxy 目标可能不同）。
    if [[ -n "$detected_url" ]] && curl -fsS --max-time 2 "$UI_BASE_URL" >/dev/null 2>&1; then
      echo "[前端] dev server 已就绪（pid=${UI_DEV_PID}，日志：${ui_log}）"

      # Umi + MFSU 在首次/缓存失效时会返回 “Bundling...” 页面；此时直接跑 Playwright 容易超时。
      # 这里等待直到首页不再是 Bundling 页面（或超时），再继续跑前端 e2e。
      local ui_ready_max_wait="${UI_READY_MAX_WAIT_SECONDS:-600}"
      if ! [[ "$ui_ready_max_wait" =~ ^[0-9]+$ ]]; then
        ui_ready_max_wait="600"
      fi
      local ui_ready_start_ts
      ui_ready_start_ts="$(date +%s)"
      while true; do
        if curl -fsS --max-time 2 "$UI_BASE_URL" -o /tmp/ragflow_ui_ready.html >/dev/null 2>&1; then
          if rg -a -q "Bundling\\.\\.\\.|Umi with MFSU" /tmp/ragflow_ui_ready.html; then
            : # still bundling
          else
            echo "[前端] dev server 页面已就绪（非 Bundling 状态）"
            return 0
          fi
        fi

        local now_ts elapsed
        now_ts="$(date +%s)"
        elapsed="$((now_ts - ui_ready_start_ts))"
        if [[ "$elapsed" -ge "$ui_ready_max_wait" ]]; then
          echo "[前端] dev server 页面长期处于 Bundling 状态（>${ui_ready_max_wait}s），可能是 MFSU 缓存失效或构建过慢" >&2
          echo "[前端] 可尝试：删除 web/src/.umi 与 web/node_modules/.cache 后重试" >&2
          return 1
        fi
        sleep 2
      done
    fi
    sleep 1
  done

  echo "[前端] dev server 启动超时（日志：${ui_log}）" >&2
  tail -n 50 "$ui_log" >&2 || true
  return 1
}

backend_e2e() {
  if ! is_true "$DO_PARSE"; then
    echo "[后端] e2e：未开启 --parse，跳过“上传 PDF + 解析 + 校验”，仅执行登录校验"
    api_login
    return 0
  fi

  echo "[后端] e2e：登录、建库、上传、解析、创建聊天应用"
  api_login
  ensure_xinference_embedding

  KB_NAME="e2e-mineru-ui-$(date +%Y%m%d-%H%M%S)"
  export KB_NAME
  KB_PAYLOAD="$(PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json, os
payload = {
  "name": os.environ["KB_NAME"],
  "language": "Chinese",
  "embd_id": f'{os.environ.get("XINFERENCE_EMBD_MODEL", "bge-m3")}@Xinference',
  "parser_id": "outlined",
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

  echo "[后端] 等待解析完成（可能需要几分钟）..."
  export KB_ID
  local parse_done="0"
  local relogin_times="0"
  local invalid_json_times="0"
  local request_fail_times="0"
  local poll_interval_seconds="${E2E_PARSE_POLL_INTERVAL_SECONDS:-5}"
  local max_rounds="${E2E_PARSE_MAX_ROUNDS:-180}"
  for i in $(seq 1 "$max_rounds"); do
    if ! curl -sS --max-time 10 -H "Authorization: $AUTH" -H 'Content-Type: application/json' \
      -X POST "$API_BASE_URL/v1/document/list?kb_id=$KB_ID" \
      -d '{}' > /tmp/ragflow_doc_list.json; then
      request_fail_times=$((request_fail_times + 1))
      if [[ "$request_fail_times" -gt 3 ]]; then
        echo "[后端] document/list 连续请求失败（超过 3 次），退出" >&2
        exit 1
      fi
      echo "[后端] document/list 请求失败，${poll_interval_seconds}s 后重试（${request_fail_times}/3）" >&2
      sleep "$poll_interval_seconds"
      continue
    fi
    request_fail_times="0"

    RES="$(PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json, os
from json import JSONDecodeError
try:
  obj = json.load(open("/tmp/ragflow_doc_list.json"))
except JSONDecodeError:
  print("ERROR invalid_json")
  raise SystemExit(0)
code = int(obj.get("code") or 0)
if code != 0:
  msg = obj.get("message") or ""
  print(f"ERROR code={code} message={msg}")
  raise SystemExit(0)
data = obj.get("data")
if isinstance(data, dict):
  items = data.get("docs") or []
else:
  items = data or []
doc_id = os.environ["DOC_ID"]
match = next((d for d in items if d.get("id") == doc_id), None)
if not match:
  print("NOT_FOUND")
else:
  print(f'run={match.get("run")} progress={match.get("progress")} chunk_num={match.get("chunk_num")}')
PY
)"
    echo "[$i] $RES"
    if echo "$RES" | rg -q '^ERROR invalid_json\\b'; then
      invalid_json_times=$((invalid_json_times + 1))
      if [[ "$invalid_json_times" -gt 3 ]]; then
        echo "[后端] document/list 连续返回非 JSON（超过 3 次），退出" >&2
        cat /tmp/ragflow_doc_list.json >&2 || true
        exit 1
      fi
      echo "[后端] document/list 返回非 JSON，${poll_interval_seconds}s 后重试（${invalid_json_times}/3）" >&2
      cat /tmp/ragflow_doc_list.json >&2 || true
      sleep "$poll_interval_seconds"
      continue
    fi
    invalid_json_times="0"
    if echo "$RES" | rg -q '^ERROR code=401\\b'; then
      relogin_times=$((relogin_times + 1))
      if [[ "$relogin_times" -gt 3 ]]; then
        echo "[后端] document/list 连续返回 401（超过 3 次），退出" >&2
        cat /tmp/ragflow_doc_list.json >&2 || true
        exit 1
      fi
      echo "[后端] document/list 返回 401，尝试重新登录刷新 Authorization（${relogin_times}/3）"
      api_login_only
      continue
    fi
    relogin_times="0"
    if echo "$RES" | rg -q '^ERROR\\b'; then
      echo "[后端] document/list 返回错误：$RES" >&2
      cat /tmp/ragflow_doc_list.json >&2 || true
      exit 1
    fi
    if echo "$RES" | rg -q 'run=3'; then
      parse_done="1"
      break
    fi
    if echo "$RES" | rg -q 'run=4'; then
      echo "解析失败" >&2
      cat /tmp/ragflow_doc_list.json >&2 || true
      echo "提示：可查看 task_executor 日志是否存在 Xinference 503（logs/task_executor_$(url_port "$API_BASE_URL").log）" >&2
      exit 1
    fi
    sleep "$poll_interval_seconds"
  done
  if [[ "$parse_done" != "1" ]]; then
    echo "解析超时：${max_rounds} 轮轮询仍未完成（doc_id=${DOC_ID:-} kb_id=${KB_ID:-}）" >&2
    echo "提示：可查看 task_executor 日志是否存在 Xinference 503（logs/task_executor_$(url_port "$API_BASE_URL").log）" >&2
    exit 1
  fi

  echo "[后端] 验证 Outlined 分片结构（封面<=3 chunk，条目标题与正文同 chunk）"
  export DOC_ID
  CHUNK_LIST_PAYLOAD="$(PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json, os
print(json.dumps({"doc_id": os.environ["DOC_ID"], "page": 1, "size": 200, "keywords": ""}, ensure_ascii=False))
PY
)"
  echo "[后端] 等待索引可检索（避免 ES refresh 延迟）..."
  found_chunks="0"
  for _ in $(seq 1 20); do
    curl -s -H "Authorization: $AUTH" -H 'Content-Type: application/json' \
      -X POST "$API_BASE_URL/v1/chunk/list" \
      -d "$CHUNK_LIST_PAYLOAD" > /tmp/ragflow_chunk_list.json
    CHUNK_CNT="$(PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json
obj = json.load(open("/tmp/ragflow_chunk_list.json"))
chunks = (obj.get("data") or {}).get("chunks") or []
print(len(chunks))
PY
)"
    if [[ "$CHUNK_CNT" != "0" ]]; then
      found_chunks="1"
      break
    fi
    sleep 1
  done
  if [[ "$found_chunks" != "1" ]]; then
    echo "[后端] chunk/list 始终为空，可能索引未写入或刷新异常（doc_id=${DOC_ID}）" >&2
    exit 1
  fi

  PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json

obj = json.load(open("/tmp/ragflow_chunk_list.json"))
chunks = (obj.get("data") or {}).get("chunks") or []
import re
from bisect import bisect_right


def page_of(ck) -> int:
    poss = ck.get("positions") or []
    if not poss:
        return -1
    first = poss[0]
    if isinstance(first, (list, tuple)) and first:
        try:
            return int(first[0])
        except Exception:
            return -1
    return -1


def is_text_chunk(ck) -> bool:
    return not bool(ck.get("doc_type_kwd"))


def pos_key(ck):
    poss = ck.get("positions") or []
    if poss and isinstance(poss[0], (list, tuple)) and len(poss[0]) >= 4:
        try:
            pn = int(poss[0][0])
        except Exception:
            pn = 10**9
        try:
            top = float(poss[0][3])
        except Exception:
            top = 10**9
        try:
            left = float(poss[0][1])
        except Exception:
            left = 10**9
        return (pn, top, left)
    return (10**9, 10**9, 10**9)


def is_image_chunk(ck) -> bool:
    return str(ck.get("doc_type_kwd") or "").strip().lower() == "image"


def is_table_chunk(ck) -> bool:
    return str(ck.get("doc_type_kwd") or "").strip().lower() == "table"


cover_text = [ck for ck in chunks if page_of(ck) == 1 and is_text_chunk(ck)]
if len(cover_text) > 3:
    raise AssertionError(f"封面页文本 chunk 过多：{len(cover_text)}（期望 <= 3）")

PUBNO_PATTERN = re.compile(r"CN\d{6,}[A-Z0-9]*")
for ck in chunks:
    if not is_text_chunk(ck):
        continue
    content = ck.get("content_with_weight") or ""
    if not isinstance(content, str) or not content.strip():
        continue
    pubs = set(PUBNO_PATTERN.findall(content))
    if len(pubs) > 1:
        raise AssertionError(f"发现多个公开号合并到一个 chunk：{sorted(pubs)[:6]}")


def assert_entry_single_chunk(pubno: str, title_line: str):
    candidates = []
    for ck in chunks:
        if not is_text_chunk(ck):
            continue
        content = ck.get("content_with_weight") or ""
        if pubno in content and ("申请日" in content) and ("摘要" in content):
            candidates.append(content)

    if not candidates:
        raise AssertionError(f"未找到包含 {pubno} 的条目文本 chunk")

    matched = [c for c in candidates if title_line in c]
    if not matched:
        sample = candidates[0][:180].replace("\n", "\\n")
        raise AssertionError(f"{pubno} 条目 chunk 未包含标题行：{title_line}；示例={sample!r}")

    for ck in chunks:
        if not is_text_chunk(ck):
            continue
        if (ck.get("content_with_weight") or "").strip() == title_line:
            raise AssertionError(f"发现标题独立成 chunk：{title_line}")


assert_entry_single_chunk("CN112877192B", "1、一种封闭式核酸检测耗材及检测方法")
assert_entry_single_chunk("CN118497321B", "1、一种基于核酸恒温扩增的核酸绝对定量系统和核酸绝对定量方法")


# 目录表/图片/表格稳定性断言：防止标题-表格-正文错乱、伪表格、图片文本冗余/错配
for ck in chunks:
    content = ck.get("content_with_weight") or ""
    if isinstance(content, str) and "FAILED TO PARSE TABLE" in content:
        raise AssertionError("存在 FAILED TO PARSE TABLE 的 chunk（应被过滤/降级）")

# 分类标题应与紧随目录表合并（避免标题独立成 chunk）
for ck in chunks:
    if not is_text_chunk(ck):
        continue
    if (ck.get("content_with_weight") or "").strip() in {"2、试剂类", "3、仪器耗材类"}:
        raise AssertionError("分类标题未并入目录表（发现独立 chunk：2、试剂类/3、仪器耗材类）")


def is_catalog_table(ck) -> bool:
    if not is_table_chunk(ck):
        return False
    content = ck.get("content_with_weight") or ""
    if not isinstance(content, str) or "<table" not in content:
        return False
    head = content[:800]
    return ("类型" in head) and ("公开号" in head) and ("标题" in head)


CATALOG_TABLE_PREFIX = re.compile(r"^\s*\d{1,3}[、.．]\s*.+类\s*\n\s*<table", re.DOTALL)
catalog_tables = [ck for ck in chunks if is_catalog_table(ck)]
if not catalog_tables:
    raise AssertionError("未找到目录表 table chunk（期望至少 1 个）")
for ck in catalog_tables:
    content = ck.get("content_with_weight") or ""
    if not CATALOG_TABLE_PREFIX.search(content):
        sample = content[:180].replace("\n", "\\n")
        raise AssertionError(f"目录表缺少分类标题或顺序错误（期望：标题在 <table> 前）：{sample!r}")
    if not content.strip().endswith("</table>"):
        sample = content[-180:].replace("\n", "\\n")
        raise AssertionError(f"目录表在 </table> 后仍有多余文本（应截断到 </table>）：{sample!r}")
    for bad in ("链接到 incoPat", "申请日", "摘要 (中文)", "摘要（中文）"):
        if bad in content:
            raise AssertionError(f"目录表被条目正文污染：命中 {bad!r}")


def is_entry_text_chunk(ck) -> bool:
    if not is_text_chunk(ck):
        return False
    content = ck.get("content_with_weight") or ""
    if not isinstance(content, str) or not content.strip():
        return False
    if "申请日" not in content or "摘要" not in content:
        return False
    if "incoPat" not in content and "incopat" not in content:
        return False
    return bool(PUBNO_PATTERN.search(content))


entry_list = sorted([(pos_key(ck), ck) for ck in chunks if is_entry_text_chunk(ck)], key=lambda x: x[0])
entry_pos = [p for p, _ in entry_list]
if not entry_list:
    raise AssertionError("未找到条目文本 chunk（用于对齐图片 chunk）")

def span_by_page(ck):
    spans = {}
    for p in ck.get("positions") or []:
        if not isinstance(p, (list, tuple)) or len(p) < 5:
            continue
        try:
            pn = int(p[0])
            top = float(p[3])
            bottom = float(p[4])
        except Exception:
            continue
        if pn not in spans:
            spans[pn] = [top, bottom]
        else:
            spans[pn][0] = min(spans[pn][0], top)
            spans[pn][1] = max(spans[pn][1], bottom)
    return {pn: (v[0], v[1]) for pn, v in spans.items()}


entry_spans = [span_by_page(ck) for _, ck in entry_list]

page_lr_bounds = {}
for _, ck in entry_list:
    for p in ck.get("positions") or []:
        if not isinstance(p, (list, tuple)) or len(p) < 5:
            continue
        pn, left, right, _, _ = p
        try:
            pn = int(pn)
            left = float(left)
            right = float(right)
        except Exception:
            continue
        b = page_lr_bounds.setdefault(pn, [10**9, -10**9])
        b[0] = min(b[0], left)
        b[1] = max(b[1], right)

for _, ck in entry_list:
    content = ck.get("content_with_weight") or ""
    if not isinstance(content, str) or len(content) <= 300:
        continue
    poss = ck.get("positions") or []
    if not poss:
        raise AssertionError("条目文本 chunk 缺少 positions（无法生成正确坐标范围）")
    heights = []
    by_page = {}
    for p in poss:
        if not isinstance(p, (list, tuple)) or len(p) < 5:
            continue
        pn = p[0]
        try:
            top = float(p[3])
            bottom = float(p[4])
        except Exception:
            continue
        by_page.setdefault(pn, []).append((top, bottom))
    for pn, spans in by_page.items():
        tops = [t for t, _ in spans]
        bottoms = [b for _, b in spans]
        if tops and bottoms:
            heights.append(max(bottoms) - min(tops))
    if heights and max(heights) < 120:
        sample = content[:160].replace("\n", "\\n")
        raise AssertionError(f"条目文本 chunk 坐标范围过小（疑似只覆盖首尾行）：h={max(heights):.1f} sample={sample!r}")

    # 横向范围：不应“像只按标题宽度”，至少覆盖同页正文列宽的大部分
    for p in poss:
        if not isinstance(p, (list, tuple)) or len(p) < 5:
            continue
        pn, left, right, _, _ = p
        try:
            pn = int(pn)
            left = float(left)
            right = float(right)
        except Exception:
            continue
        span = None
        if pn in page_lr_bounds and page_lr_bounds[pn][1] > page_lr_bounds[pn][0]:
            span = float(page_lr_bounds[pn][1] - page_lr_bounds[pn][0])
        if not span or span <= 0:
            continue
        width = right - left
        if width > 0 and width < 0.60 * span:
            sample = content[:160].replace("\n", "\\n")
            raise AssertionError(f"条目文本 chunk 横向范围过窄（疑似只按标题宽度）：w={width:.1f} span={span:.1f} page={pn} sample={sample!r}")

for img_ck in sorted([ck for ck in chunks if is_image_chunk(ck)], key=pos_key):
    content = img_ck.get("content_with_weight") or ""
    if not isinstance(content, str):
        continue
    if pos_key(img_ck)[0] >= 2 and content.strip() == "IMAGE":
        raise AssertionError("发现图片 chunk 仍为 IMAGE 占位符（应对齐到所属条目文本）")
    if content.count("链接到 incoPat") > 1:
        raise AssertionError("图片 chunk 文本出现重复（链接到 incoPat 多次出现）")

    pubs = set(PUBNO_PATTERN.findall(content))
    if not pubs:
        # 封面/装饰图等：跳过
        continue
    if len(pubs) > 1:
        raise AssertionError(f"图片 chunk 混入多个公开号：{sorted(pubs)[:6]}")

    p = pos_key(img_ck)
    ins = bisect_right(entry_pos, p)
    prev_idx = ins - 1 if ins - 1 >= 0 else None
    next_idx = ins if ins < len(entry_list) else None
    candidates = []
    if prev_idx is not None:
        candidates.append(prev_idx)
    if next_idx is not None:
        candidates.append(next_idx)
    if not candidates:
        continue

    def score(pos2):
        dp = abs(int(pos2[0]) - int(p[0]))
        dt = abs(float(pos2[1]) - float(p[1]))
        return dp * 1_000_000.0 + dt

    # 与后端对齐逻辑保持一致：若图片 bbox 落在某条目文本 bbox 的纵向范围内，优先绑定该条目（比“就近”更稳）
    best_idx = None
    img_pn = None
    img_top = None
    img_bottom = None
    poss = img_ck.get("positions") or []
    if poss and isinstance(poss[0], (list, tuple)) and len(poss[0]) >= 5:
        try:
            img_pn = int(poss[0][0])
            img_top = float(poss[0][3])
            img_bottom = float(poss[0][4])
        except Exception:
            img_pn = None
            img_top = None
            img_bottom = None

    def overlaps(span):
        if img_top is None or img_bottom is None:
            return False
        return not (img_bottom < span[0] or img_top > span[1])

    if img_pn is not None:
        if prev_idx is not None and (img_pn in entry_spans[prev_idx]) and overlaps(entry_spans[prev_idx][img_pn]):
            best_idx = prev_idx
        elif next_idx is not None and (img_pn in entry_spans[next_idx]) and overlaps(entry_spans[next_idx][img_pn]):
            best_idx = next_idx

    if best_idx is None:
        best_idx = min(candidates, key=lambda i: score(entry_pos[i]))
    expected = entry_list[best_idx][1]
    expected_text = (expected.get("content_with_weight") or "").strip()
    if content.strip() != expected_text:
        sample = content[:160].replace("\n", "\\n")
        raise AssertionError(f"图片 chunk 未对齐到所属条目文本（pos={p}）：{sample!r}")

print("outlined_chunking_ok", {"cover_text_chunks": len(cover_text)})
PY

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

  echo "[后端] 验证检索结果包含 image_id"
  export KB_ID QUESTION
  RETR_PAYLOAD="$(PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json, os
payload = {"kb_id": os.environ["KB_ID"], "question": os.environ["QUESTION"], "top_k": 10, "page": 1, "size": 10}
print(json.dumps(payload, ensure_ascii=False))
PY
)"
  curl -s -H "Authorization: $AUTH" -H 'Content-Type: application/json' \
    -X POST "$API_BASE_URL/v1/chunk/retrieval_test" \
    -d "$RETR_PAYLOAD" > /tmp/ragflow_retrieval.json

  PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json
obj = json.load(open("/tmp/ragflow_retrieval.json"))
chunks = (obj.get("data") or {}).get("chunks", [])
with_image = [c for c in chunks if c.get("image_id")]
print("chunks=", len(chunks), "with_image=", len(with_image))
if not with_image:
  raise SystemExit("retrieval_test 未返回包含 image_id 的 chunk")
PY

  echo "[后端] 验证问答最终包含 [ID:n]（只返回图片）"
  ASK_PAYLOAD="$(PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json, os
payload = {"question": os.environ["QUESTION"], "kb_ids": [os.environ["KB_ID"]]}
print(json.dumps(payload, ensure_ascii=False))
PY
)"

  curl -sN --max-time 600 -H "Authorization: $AUTH" -H 'Content-Type: application/json' \
    -X POST "$API_BASE_URL/v1/conversation/ask" \
    -d "$ASK_PAYLOAD" > /tmp/ragflow_ask_stream.txt

  rg -q "\\[ID:" /tmp/ragflow_ask_stream.txt || { echo "问答输出未包含 [ID:n]" >&2; exit 1; }

  echo "[后端] 验证只返回图片时优先返回“摘要附图”本体（doc_type=image，且与 CN112877192B 匹配）"
  PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json
import re

path = "/tmp/ragflow_ask_stream.txt"
last = None
with open(path, "r", encoding="utf-8", errors="ignore") as f:
    for line in f:
        line = line.strip()
        if not line.startswith("data:"):
            continue
        payload = line[len("data:") :].strip()
        try:
            obj = json.loads(payload)
        except Exception:
            continue
        data = obj.get("data")
        if isinstance(data, dict) and isinstance(data.get("reference"), dict):
            last = obj

assert last, "未在流式输出中找到 reference"
answer = (last.get("data") or {}).get("answer") or ""
refs = (last.get("data") or {}).get("reference") or {}
chunks = refs.get("chunks") or []
ids = [int(x) for x in re.findall(r"\[ID:(\d+)\]", answer)]

assert ids, f"未解析到 [ID:n]：{answer!r}"
assert chunks, "reference.chunks 为空"

first_idx = ids[0]
assert 0 <= first_idx < len(chunks), f"ID 越界：{first_idx} / {len(chunks)}"
first = chunks[first_idx]

doc_type = str(first.get("doc_type") or "").strip().lower()
assert doc_type == "image", f"期望 doc_type=image，实际为：{first.get('doc_type')!r}"

content = first.get("content") or ""
if ("CN112877192B" not in content) and ("一种封闭式核酸检测耗材及检测方法" not in content):
    raise AssertionError("返回的图片 chunk 未匹配 CN112877192B/标题，可能选错图片")

image_id = first.get("image_id") or ""
assert image_id, "reference.chunks[ID] 未包含 image_id"
print(image_id)
PY

  IMAGE_ID="$(PYTHONPATH="$ROOT_DIR" uv run python - <<'PY'
import json
import re

last = None
for line in open("/tmp/ragflow_ask_stream.txt", "r", encoding="utf-8", errors="ignore"):
    line = line.strip()
    if not line.startswith("data:"):
        continue
    payload = line[len("data:") :].strip()
    try:
        obj = json.loads(payload)
    except Exception:
        continue
    data = obj.get("data")
    if isinstance(data, dict) and isinstance(data.get("reference"), dict):
        last = obj

assert last, "未在流式输出中找到 reference"
answer = (last.get("data") or {}).get("answer") or ""
chunks = ((last.get("data") or {}).get("reference") or {}).get("chunks") or []
ids = [int(x) for x in re.findall(r"\[ID:(\d+)\]", answer)]
idx = ids[0]
print((chunks[idx].get("image_id") or "").strip())
PY
)"
  if [[ -z "$IMAGE_ID" ]]; then
    echo "未解析到 image_id，无法验证图片尺寸" >&2
    exit 1
  fi

  OUT_IMG="/tmp/ragflow_only_image_first.jpg"
  curl -s -H "Authorization: $AUTH" "$API_BASE_URL/v1/document/image/$IMAGE_ID" -o "$OUT_IMG"
  PYTHONPATH="$ROOT_DIR" uv run python - <<PY
from PIL import Image
im = Image.open("$OUT_IMG")
w, h = im.size
print("only_image_first_size", (w, h))
assert w > h, "期望返回的摘要附图为横向图（w>h）"
assert w >= 200 and h >= 80, "返回图片尺寸过小，疑似误选文本截屏/无效图"
PY
}

frontend_e2e() {
  if [[ -z "$DIALOG_ID" ]]; then
    DIALOG_ID="${E2E_DIALOG_ID:-}"
  fi
  if [[ -z "$DIALOG_ID" ]]; then
    echo "缺少 dialog id：请使用 --dialog-id=... 或设置环境变量 E2E_DIALOG_ID" >&2
    exit 2
  fi

  if [[ -z "$AUTH" ]]; then
    api_login
  fi

  ensure_frontend_deps
  ensure_playwright

  start_ui_dev_server

  echo "[前端] 运行 Playwright UI e2e (HEADLESS=${HEADLESS})"
  export UI_BASE_URL
  export RAGFLOW_E2E=1
  export E2E_HEADLESS="$HEADLESS"
  export E2E_EMAIL="$EMAIL"
  export E2E_PASSWORD="$PASSWORD"
  export E2E_AUTHORIZATION="$AUTH"
  export E2E_TOKEN="$ACCESS_TOKEN"
  export E2E_USER_INFO="$USER_INFO"
  export E2E_DIALOG_ID="$DIALOG_ID"
  export E2E_QUESTION="$QUESTION"
  if is_true "$NO_EXIT"; then
    export E2E_KEEP_OPEN="true"
  else
    export E2E_KEEP_OPEN="false"
  fi

  local e2e_rc=0
  if (cd web && npm run e2e:ui); then
    e2e_rc=0
  else
    e2e_rc=$?
  fi
  if [[ $e2e_rc -ne 0 ]]; then
    echo "[前端] UI e2e 失败，退出码=$e2e_rc" >&2
    if ! is_true "$NO_EXIT"; then
      exit "$e2e_rc"
    fi
  fi
}

case "$E2E_MODE" in
  all)
    maybe_isolate_ports_for_headless
    backend_e2e
    frontend_e2e
    ;;
  backend)
    maybe_isolate_ports_for_headless
    backend_e2e
    ;;
  frontend)
    maybe_isolate_ports_for_headless
    frontend_e2e
    ;;
esac

echo "[完成]"
echo "E2E_MODE=$E2E_MODE"
echo "UI_BASE_URL=$UI_BASE_URL"
echo "API_BASE_URL=$API_BASE_URL"
echo "OUTLINED_API_BASE_URL=$OUTLINED_API_BASE_URL"
if [[ -n "$KB_NAME" ]]; then echo "KB_NAME=$KB_NAME"; fi
if [[ -n "$KB_ID" ]]; then echo "KB_ID=$KB_ID"; fi
if [[ -n "$DOC_ID" ]]; then echo "DOC_ID=$DOC_ID"; fi
if [[ -n "$DIALOG_NAME" ]]; then echo "DIALOG_NAME=$DIALOG_NAME"; fi
echo "DIALOG_ID=$DIALOG_ID"

if is_true "$NO_EXIT"; then
  echo
  echo "已开启不自动退出："
  if [[ -n "$DIALOG_ID" ]]; then
    if [[ -n "${UI_DEV_PID:-}" ]] && curl -fsS --max-time 2 "$UI_BASE_URL" >/dev/null 2>&1; then
      echo "- 可手动打开：$UI_BASE_URL/next-chat/$DIALOG_ID"
    else
      echo "- 前端未由脚本自动启动（或不可访问），当前 UI_BASE_URL=$UI_BASE_URL"
      echo "  如需手动查看：请启动前端并代理到 API_BASE_URL=${API_BASE_URL}，然后打开 /next-chat/$DIALOG_ID"
    fi
    echo "- 登录账号：$EMAIL"
  fi
  echo "- 退出脚本：Ctrl+C"
  set +e
  while true; do
    sleep 3600 || true
  done
fi
