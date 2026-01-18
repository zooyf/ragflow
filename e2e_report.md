# RAGFlow e2e 验证报告（MinerU / 含图问答）

## 摘要
- 目标：验证文档解析、分块与含图问答链路在当前提交可正常工作，并可展示图片。
- 结论：e2e 全流程走通；检索结果与问答引用均带 `image_id`，回答最终会被后处理为 `[ID:n]` 引用列表，可触发前端图片展示；UI e2e（Playwright）验证通过。

## 环境与配置
- RAGFlow 后端：`http://localhost:9380`
- MinerU API：`http://localhost:8886`（建议 `MINERU_DEVICE_MODE=cpu`）
- Xinference：`http://localhost:9997`
- LLM：OpenAI-Compatible（DeepSeek-R1）
- Embedding：Xinference `bge-m3`
- Reranker：Xinference `bge-reranker-v2-m3`

## 测试数据
- PDF：`/Users/jasonyu/Documents/shared/Local/ragflow 客户/知识产权部-知识库素材收集/4-友商专利分析报告/【专利情报】国内IVD行业新增授权专利公开情况-20250515.pdf`
- 问题：`一种封闭式核酸检测耗材及检测方法`
- 问答提示：`一种封闭式核酸检测耗材及检测方法，只返回内容里的图片`

## 关键配置（创建知识库时）
- `parser_id`: `naive`
- `parser_config.layout_recognize`: `mineru-from-env-1@MinerU`
- `parser_config.chunk_token_num`: `512`
- `parser_config.image_context_size`: `256`
- `parser_config.table_context_size`: `256`
- `parser_config.mineru_parse_method`: `auto`

## e2e 结果（本次验证）
- 知识库：`a83c745cf45411f0af5a5d92fb29f316`
- 文档：`a855e27af45411f0af5a5d92fb29f316`
- 解析：`run=3`，`chunk_num=82`；MinerU Parsed 263 blocks，Task done 192.16s
- retrieval_test：10 条 chunk 均带 `image_id`
- conversation/ask：最终回答为 `[ID:0] [ID:1] [ID:2]`，reference 中 chunk 均带 `image_id`
- UI e2e：`scripts/run_ui_e2e.sh --headless` 通过（Playwright 1 passed）

## 说明
- 前端图片展示依赖 `[ID:n]` 引用标记与 `image_id` 引用列表匹配；当前链路已满足。
- 对 `/v1/conversation/ask` 的 SSE 流式响应：中间 token 可能会短暂出现模型输出，但最终事件会被后处理为“仅图片引用”的 `[ID:n]` 列表。

## 如何显式运行 e2e（命令行可复现）
> 注意：请在仓库根目录执行，使用 `uv` 运行 Python 脚本。

### 0) 准备环境变量
```bash
export BASE_URL='http://localhost:9380'
export EMAIL='mineru_test_20260118@example.com'
export PASSWORD='Test@123456'
export PDF_PATH='/Users/jasonyu/Documents/shared/Local/ragflow 客户/知识产权部-知识库素材收集/4-友商专利分析报告/【专利情报】国内IVD行业新增授权专利公开情况-20250515.pdf'
```
> 注意：每次登录都会刷新用户的 `access_token`，旧的 `AUTH` 会失效；建议每次跑 e2e 都重新执行“登录获取 Authorization”步骤。

### 1) 登录获取 Authorization
```bash
ENC_PASS=$(PYTHONPATH=$(pwd) uv run python -m api.utils.crypt "$PASSWORD" | head -n1)
LOGIN_PAYLOAD=$(PYTHONPATH=$(pwd) uv run python - <<'PY'
import json, os
print(json.dumps({"email": os.environ["EMAIL"], "password": os.environ["ENC_PASS"]}, ensure_ascii=False))
PY
)

curl -s -D /tmp/ragflow_login.headers -o /tmp/ragflow_login.json \
  -H 'Content-Type: application/json' \
  -X POST "$BASE_URL/v1/user/login" \
  -d "$LOGIN_PAYLOAD"

export AUTH=$(rg -i '^Authorization:' /tmp/ragflow_login.headers | head -n1 | awk '{print $2}' | tr -d '\r')
```

### 2) 创建知识库（MinerU）
```bash
KB_NAME="e2e-mineru-$(date +%Y%m%d-%H%M%S)"
KB_PAYLOAD=$(PYTHONPATH=$(pwd) uv run python - <<'PY'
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
)

curl -s -H "Authorization: $AUTH" -H 'Content-Type: application/json' \
  -X POST "$BASE_URL/v1/kb/create" \
  -d "$KB_PAYLOAD" > /tmp/ragflow_kb_create.json

export KB_ID=$(PYTHONPATH=$(pwd) uv run python - <<'PY'
import json
print(json.load(open('/tmp/ragflow_kb_create.json'))['data']['kb_id'])
PY
)
```

### 3) 上传 PDF
```bash
curl -s -H "Authorization: $AUTH" \
  -F "kb_id=$KB_ID" \
  -F "file=@$PDF_PATH" \
  "$BASE_URL/v1/document/upload" > /tmp/ragflow_doc_upload.json

export DOC_ID=$(PYTHONPATH=$(pwd) uv run python - <<'PY'
import json
print(json.load(open('/tmp/ragflow_doc_upload.json'))['data'][0]['id'])
PY
)
```

### 4) 触发解析
```bash
RUN_PAYLOAD=$(PYTHONPATH=$(pwd) uv run python - <<'PY'
import json, os
payload = {"doc_ids": [os.environ["DOC_ID"]], "run": 1, "delete": True, "apply_kb": True}
print(json.dumps(payload))
PY
)

curl -s -H "Authorization: $AUTH" -H 'Content-Type: application/json' \
  -X POST "$BASE_URL/v1/document/run" \
  -d "$RUN_PAYLOAD" > /tmp/ragflow_doc_run.json
```

### 5) 轮询解析状态（直到 run=3）
```bash
for i in $(seq 1 80); do
  curl -s -H "Authorization: $AUTH" -H 'Content-Type: application/json' \
    -X POST "$BASE_URL/v1/document/list?kb_id=$KB_ID" \
    -d '{}' > /tmp/ragflow_doc_list.json

  RES=$(PYTHONPATH=$(pwd) uv run python - <<'PY'
import json, os
obj = json.load(open('/tmp/ragflow_doc_list.json'))
items = obj.get('data', {}).get('docs', []) if isinstance(obj.get('data'), dict) else obj.get('data', [])
DOC_ID = os.environ.get('DOC_ID')
match = None
for d in items:
    if d.get('id') == DOC_ID:
        match = d
        break
if not match:
    print('NOT_FOUND')
else:
    print(f"run={match.get('run')} progress={match.get('progress')} chunk_num={match.get('chunk_num')}")
PY
)
  echo "[$i] $RES"
  echo "$RES" | rg -q 'run=3' && break
  echo "$RES" | rg -q 'run=4' && break
  sleep 5
done
```

### 6) 检索验证（应返回带 image_id 的 chunk）
```bash
QUESTION='一种封闭式核酸检测耗材及检测方法'
RETR_PAYLOAD=$(PYTHONPATH=$(pwd) uv run python - <<'PY'
import json, os
payload = {"kb_id": os.environ["KB_ID"], "question": os.environ["QUESTION"], "top_k": 10, "page": 1, "size": 10}
print(json.dumps(payload, ensure_ascii=False))
PY
)

curl -s -H "Authorization: $AUTH" -H 'Content-Type: application/json' \
  -X POST "$BASE_URL/v1/chunk/retrieval_test" \
  -d "$RETR_PAYLOAD" > /tmp/ragflow_retrieval.json

PYTHONPATH=$(pwd) uv run python - <<'PY'
import json
obj = json.load(open('/tmp/ragflow_retrieval.json'))
items = obj.get('data', {}).get('chunks', [])
with_image = [c for c in items if c.get('image_id')]
print('chunks=', len(items), 'with_image=', len(with_image))
PY
```

### 7) 问答验证（应出现 [ID:n]）
```bash
QUESTION='一种封闭式核酸检测耗材及检测方法，只返回内容里的图片'
ASK_PAYLOAD=$(PYTHONPATH=$(pwd) uv run python - <<'PY'
import json, os
payload = {"question": os.environ["QUESTION"], "kb_ids": [os.environ["KB_ID"]]}
print(json.dumps(payload, ensure_ascii=False))
PY
)

curl -sN -H "Authorization: $AUTH" -H 'Content-Type: application/json' \
  -X POST "$BASE_URL/v1/conversation/ask" \
  -d "$ASK_PAYLOAD" > /tmp/ragflow_ask_stream.txt

rg -n "\[ID" /tmp/ragflow_ask_stream.txt
```

## UI 验证（可选）
- 打开聊天模块，选择刚创建的知识库。
- 输入：`一种封闭式核酸检测耗材及检测方法，只返回内容里的图片`
- 观察引用区是否展示图片。

## UI e2e（Playwright，一键）
> 该脚本支持 3 种模式：只后端、只前端、全部（默认）。  
> 只前端模式需要指定已有 `dialog_id`（可先跑一次后端/全部模式获得）。

全部（后端+前端，默认）：
```bash
bash scripts/run_ui_e2e.sh --headless=false
```

无头运行：
```bash
bash scripts/run_ui_e2e.sh --headless
```

只后端（登录→建库→上传→解析→建聊天应用，并验证检索/问答含图）：
```bash
bash scripts/run_ui_e2e.sh --e2e=backend
```

只前端（UI e2e，仅跑 Playwright；需要已有 dialog id）：
```bash
bash scripts/run_ui_e2e.sh --e2e=frontend --dialog-id=<DIALOG_ID> --headless=false
```

跑完不自动退出（方便手动打开页面查看）：
```bash
bash scripts/run_ui_e2e.sh --no-exit --headless=false
```
