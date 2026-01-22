---
sidebar_position: 99
slug: /develop/doc_parse_mineru_xinference
---

# MinerU + Xinference 文档解析（本地开发与 UI E2E）

本文用于在本地启用 **MinerU**（PDF 解析）与 **Xinference**（Embedding/Rerank），并结合 `scripts/run_ui_e2e.sh` 做端到端验证。

## 1. 安装（可选依赖）

本仓库已在 `pyproject.toml` 中新增可选依赖组：`doc-parse`（包含 `mineru[core]` 与 `xinference`）。

推荐安装方式（一次装齐该组依赖）：

```bash
uv sync --python 3.12 --group doc-parse
```

按需单独安装 MinerU（使用 `.venv` 的 Python 3.12）：

```bash
uv pip install --python .venv/bin/python "mineru[core]"
```

## 2. 启动 MinerU API（端口 8886）

```bash
nohup uv run mineru-api --host 0.0.0.0 --port 8886
```

确认 `openapi.json` 可访问：

```bash
curl -sS http://127.0.0.1:8886/openapi.json | head
```

## 3. 启动 Xinference（端口 9997）并加载模型

启动本地服务：

```bash
xinference-local --host 0.0.0.0 --port 9997 &
```

加载（会触发模型下载/加载）：

```bash
xinference launch --model-name bce-reranker-base_v1 --model-type rerank
xinference launch --model-name bge-m3 --model-type embedding
xinference launch --model-name bge-reranker-v2-m3 --model-type rerank
```

## 4. 运行 UI E2E：`scripts/run_ui_e2e.sh`

脚本在开启 `--parse` 时会在后端侧执行：登录、建库、上传 PDF、解析、创建聊天应用，并在前端用 Playwright 验证“只返回图片”的聊天渲染效果；未开启 `--parse` 时会跳过解析相关流程，适合复用已有 `dialog_id` 快速跑 UI 用例。

### 4.1 参数速查

```bash
bash scripts/run_ui_e2e.sh \
  --e2e=all|backend|frontend \
  --headless[=true|false] \
  --no-exit[=true|false] \
  --dialog-id=<DIALOG_ID> \
  --ui-base-url=http://127.0.0.1:8000 \
  --api-base-url=http://127.0.0.1:9380 \
  --outlined-api-base-url=http://127.0.0.1:9888 \
  --xinference-base-url=http://127.0.0.1:9997 \
  --email=<EMAIL> \
  --password=<PASS> \
  --pdf-path=<PATH> \
  --question=<TEXT>
```

说明：

- `--e2e=all`：全流程（后端 + 前端），默认值。
- `--e2e=backend`：只跑后端链路；开启 `--parse` 时包含上传/解析/校验，不带 `--parse` 时仅做登录校验。
- `--e2e=frontend`：只跑前端 UI 用例（必须提供 `--dialog-id` 或环境变量 `E2E_DIALOG_ID`）。
- 非 `frontend` 模式下会校验 `--pdf-path` 指定的文件存在，否则直接退出。

### 4.2 常用示例

常用示例：

```bash
# 全流程（后端+前端），有头运行，方便观察页面
bash scripts/run_ui_e2e.sh --parse --headless=false

# 只跑后端 e2e
bash scripts/run_ui_e2e.sh --parse --e2e=backend

# 只跑前端 UI e2e（需要已有 dialog id）
bash scripts/run_ui_e2e.sh --e2e=frontend --dialog-id=<DIALOG_ID>
```

注意事项：

- 仅在开启 `--parse` 时需要本地服务：MinerU（默认 `8886`）、Xinference（默认 `9997`，可用 `--xinference-base-url` 覆盖）。
- 脚本会输出 `KB_ID`、`DOC_ID`、`DIALOG_ID`，便于后续复用。
- Headless 或 `--no-exit` 场景下脚本会尝试自动启动后端/前端并做端口隔离；日志在 `logs/`。

## 5. 最快速（不使用该 e2e 脚本）启动项目

### 5.1 启动依赖服务（MySQL/ES/Redis/MinIO）

```bash
docker compose -f docker/docker-compose-base.yml up -d
```

### 5.2 启动后端（源码模式）

```bash
export PYTHONPATH="$(pwd)"
bash docker/launch_backend_service.sh
```

### 5.3 启动前端（开发模式）

```bash
cd web
npm ci
RAGFLOW_API_BASE_URL="http://127.0.0.1:9380/" npm run dev
```

如果需要走 MinerU + Outlined 的解析链路，请同时启动 MinerU（第 2 节）与 Xinference（第 3 节）。在需要单独启动 Outlined API 服务时，可参考 `scripts/run_ui_e2e.sh` 中的启动方式与端口约定（默认 `9888`）。
