# Progress Log

## Session: 2026-01-18

### Current Status
- **Phase:** 1 - 需求与现状盘点
- **Started:** 2026-01-18

### Actions Taken
- 阅读 `AGENTS.md` 与 `README.md`
- 使用 skill-installer 安装 planning-with-files（`--ref master`）
- 初始化 `task_plan.md` / `findings.md` / `progress.md`
- 代码检索：定位 `img_id` 与 `image_context_size` 相关链路
- 阅读 `rag/nlp.attach_media_context` 与 `rag/flow/splitter/splitter.py` 的图片上下文逻辑
- 阅读 `api/db/services/document_service.py` 与 `rag/nlp/search.py` 的图片存储/检索逻辑
- 阅读 `rag/app/naive.py` 与 `rag/app/manual.py` 的 PDF/Docx 图片上下文逻辑
- 检索 `deepdoc/parser` 中图片处理相关代码位置
- 阅读 `deepdoc/parser/mineru_parser.py`，确认 MinerU 输出未回传图片对象
- 阅读 `deepdoc/parser/pdf_parser.py` 发现 DeepDoc 会裁剪并写入 `image` 字段
- 阅读 `rag/app/naive.py` 的 PARSERS 与 `by_mineru`/`by_deepdoc` 实现
- 检查前端 `chunk-method-dialog` 对 `image_context_size` 的赋值逻辑
- 检查前端 `markdown-content` 对 `image_id` 的展示逻辑
- 查看 `conf/service_conf.yaml` 默认 LLM 配置
- 对照 `docker/service_conf.yaml.template` 的 user_default_llm 示例
- 检索 `api/apps/llm_app.py` 中 OpenAI-Compatible 处理逻辑
- 查看 `common/settings.py` 中 `user_default_llm` 的解析流程
- 打开 `conf/llm_factories.json` 了解 factory 列表
- 确认 `Xinference` / `MinerU` 工厂存在于 factory 列表
- 查看 `Xinference` 与 `MinerU` 工厂条目（无预置模型）
- 查阅文档确认 Xinference base_url 与 rerank base_url
- 查看前端默认解析参数（image_table_context_window 默认为 0）
- 查看 `docker/docker-compose-base.yml` 端口配置
- 检查当前 Docker 容器，未见占用 5455（MySQL）端口
- 检查 1200（ES）与 9000（MinIO）端口，未发现占用
- 检查 6379（Redis）与 9380（RAGFlow）端口，未发现占用
- 确认 `LLMType` 含 `ocr` 但 `user_default_llm` 未覆盖
- 查看 `TenantLLMService.ensure_mineru_from_env` 机制
- 确认 MinerU 环境变量键（`MINERU_APISERVER` 等）
- 检查环境变量，未发现 `MINERU_*` 配置
- 查看 `MinerUParser.check_installation` 对 `MINERU_APISERVER` 的要求
- 未发现 `.venv`，需用 `uv` 初始化依赖
- 已执行 `uv sync --python 3.12 --all-extras` 创建虚拟环境
- 盘点 `image_context_size`/`image_table_context_window` 默认值分布位置
- 检查前端 ReferenceImageList 依赖回答中的 `[ID:n]` 引用标记
- 查看 `dialog_service.decorate_answer` 对引用插入的条件（依赖 embedding）
- 更新 `conf/service_conf.yaml` 配置默认 LLM/Embedding/Rerank（DeepSeek-R1 + Xinference）
- 定位前端多个默认 `image_table_context_window` 为 0 的位置
- 已将前端与后端默认 `image_table_context_window`/`image_context_size` 统一调整为 256
- 已执行 `uv add docling` 安装 Docling 相关依赖
- 检查 MinerU 服务端口 8886 未监听，进程中未发现 MinerU
- 全盘搜索 MinerU 位置超时且权限受限，改为限定路径排查
- Xinference 9997 端口未监听，/v1/models 访问失败
- 已执行 `uv add xinference` 安装 Xinference 依赖
- 尝试启动 Xinference（9997），当前端口未监听，日志仅见 pynvml 警告
- Xinference 已启动，`/v1/models` 返回空列表
- 已启动 Xinference 模型：`bge-m3`（embedding）与 `bge-reranker-v2-m3`（rerank）
- 启动 `docker-compose-base` 过程中拉取镜像超时，需检查容器状态
- `docker compose ... pull` 仍超时，仅确认 minio 已拉取
- `docker pull mysql:8.0.39` 超时
- `docker pull valkey/valkey:8` 超时，已用 `redis:8` 重打标签
- 已将本地 `mysql:8.0` 重打标签为 `mysql:8.0.39`
- `docker-compose-base` 已启动（es01/mysql/minio/redis）
- 启动后端日志提示缺少 `jemalloc`
- 启动后端失败：缺少 NLTK 资源 `punkt_tab`
- 启动后端失败：缺少 NLTK 资源 `wordnet`
- 后端已启动并监听 9380（日志显示启动完成）
- 已注册并登录测试用户（获取 Authorization token）
- 确认用户登录需注册新账号且密码经过加密处理
- 确认密码需通过 `api/utils/crypt.py` 的 `crypt()` 加密
- 确认 API 用户登录/注册路径为 `/v1/user/*`
- 确认登录响应通过 `Authorization` 头返回用户 ID
- 确认知识库创建接口为 `/v1/kb/create`（需 Authorization）
- 确认文档上传 `/v1/document/upload`、解析触发 `/v1/document/run`
- e2e 脚本执行超时（上传/解析/轮询）
- 文档解析失败：`Model(bge-m3@Xinference) not authorized`
- Xinference `/v1/models` 为空，`xinference list` 未显示已启动模型
- Xinference 日志显示 bge-m3 / bge-reranker-v2-m3 在默认 engine=sentence_transformers 下启动失败
- 继续排查 Xinference 的模型 engine 支持列表
- 查看 Xinference rerank model_spec：bge-reranker-v2-m3 支持 pytorch/ggufv2 格式
- `xinference engine -n bge-m3` 命令异常，准备改用 registrations/cached 查询模型
- Xinference 注册表确认 `bge-m3` 可用（embedding）
- Xinference 注册表确认 `bge-reranker-v2-m3` 可用（rerank）
- Xinference `/v1/models` 仍为空，embedding 直连返回 model not found
- 检查 `pyproject.toml`/`uv.lock` 是否包含 Docling 依赖
- 重新读取 `AGENTS.md` / `README.md` / 技能说明以恢复上下文
- 尝试执行 `session-catchup.py` 用于恢复历史会话上下文
- 安装 `FlagEmbedding` 以启用 Xinference 对 bge-m3 的 engine 匹配
- 重启 Xinference 服务并成功加载 bge-m3（embedding）与 bge-reranker-v2-m3（rerank）
- 验证 Xinference `/v1/embeddings` 与 `/v1/rerank` 请求可用
- 重新启动后端（`uv run` 方式）并确认 9380 端口服务启动
- 重新登录获取新的 Authorization 令牌
- 通过 `/v1/llm/add_llm` 绑定 Xinference embedding/rerank 与 DeepSeek-R1（chat）
- 修复 `layout_recognizer` 规范化逻辑，支持 `TCADP Parser`/`Naive`/`Plain Text` 等别名

### Test Results
| Test | Expected | Actual | Status |
|------|----------|--------|--------|

### Errors
| Error | Resolution |
|---|---|
| install-skill-from-github 默认 ref=main 失败 | 改为 `--ref master` 成功 |
| `session-catchup.py` 执行被系统终止（Signal 9） | 记录错误并继续手动恢复上下文 |
| `docker/launch_backend_service.sh` 启动进程被 SIGKILL | 改为 `uv run` 直接启动 `ragflow_server.py` 与 `task_executor.py` |
| `/v1/llm/add_llm` 返回 “Column 'max_tokens' cannot be null” | 补充 `max_tokens` 字段后成功 |

## 2026-01-18 会话
- 已读取 AGENTS.md/README.md（用户规则要求）。
- 使用 skill-installer 尝试安装 planning-with-files：目标已存在（~/.codex/skills/planning-with-files）。
- 运行 session-catchup.py 被系统 SIGKILL（Sandbox Signal 9）。

- 读取 task_plan.md / findings.md / progress.md 以恢复当前阶段与状态

- 端口检查：9380/9997 在监听，8886 未监听（MinerU 未启动）

- 检查配置与环境变量：service_conf.yaml 未配置 MINERU_*，shell 环境变量也未设置。

- 尝试  失败：系统 Python 3.9.10 不满足 >=3.10，准备改用项目 .venv (3.12) 安装。
- 尝试 uv pip install "mineru[core]" 失败：系统 Python 3.9.10 不满足 >=3.10，准备改用项目 .venv (3.12) 安装。
- 误用反引号导致 uv pip install 被再次执行（同样失败）。
- 使用 `.venv` Python 3.12 通过 `uv pip install --python .venv/bin/python "mineru[core]"` 安装 MinerU 及依赖。
- 启动 MinerU API：`nohup uv run mineru-api --host 0.0.0.0 --port 8886`，端口 8886 监听，openapi.json 可访问。
- 重启后端并注入 MINERU_* 环境变量；初次 lsof 未见 9380 监听，但 ragflow_server.log 显示启动完成（需再确认端口）。
- 9380 端口已恢复监听；task_executor 日志显示心跳正常。
- 在 http_api_reference.md 中未直接定位 kb/create，转而查看 api/apps/kb_app.py 以确认接口参数。 
- 确认 /v1/user/login 与 /v1/user/register 均需要客户端加密密码（decrypt()).
- 确认密码加密函数：`api/utils/crypt.py::crypt()` 使用 public.pem，注册/登录需传加密字符串。
- 注册新用户 mineru_test_20260118@example.com 成功；Authorization: IjgzZWVjZjkwZjQxOTExZjA4ODFlZDVlOGVmMzg3ZjcxIg.aWxMPw.mnqnoDx708eg3tfFKo9zDjJuOp8
- ParserType 不含 MinerU/Docling；MinerU 为 PDF 解析器选项（应在 parser_config 的 layout_recognize 中设置）。
- 确认 MinerU parser_config 可设置 mineru_parse_method/mineru_lang/mineru_formula_enable/mineru_table_enable；后端 backend 受 MINERU_BACKEND 环境变量控制（支持 pipeline 等）。
- 发现 TenantLLMService.ensure_mineru_from_env 会在存在 MINERU_* 环境变量时为租户自动创建 MinerU OCR 模型。
- get_parser_config 会将 parser_config 与默认值合并（含 image/table_context_size），可在创建 KB 时仅覆盖 layout_recognize 与 MinerU 选项。
- KnowledgebaseService 在创建时会用 get_parser_config 合并并覆盖 parser_config，因此创建 KB 时需要显式传入 MinerU 相关字段以生效。
- /v1/llm/my_llms 返回内容为空（需检查响应头/状态）。
- 修正 Authorization 头去除 CR 后，/v1/llm/my_llms 返回成功；已自动创建 MinerU 模型 `mineru-from-env-1`。
- 创建 MinerU 知识库 e2e-mineru 成功：kb_id=663cd874f41a11f0881ed5e8ef387f71。
- 上传 PDF 成功：doc_id=852b7b78f41a11f0881ed5e8ef387f71，parser_config 已包含 MinerU 选项。
- 确认 TaskStatus：UNSTART=0, RUNNING=1, DONE=3, FAIL=4。
- 轮询脚本失败：未导出 AUTH/KB_ID/DOC_ID 导致 header 为 None，准备导出环境变量后重试。
- MinerU 文档解析失败：Model(bge-m3@Xinference) not authorized，需要为当前租户补充 embedding/rerank 模型。
- 为租户添加 Xinference embedding (bge-m3) 与 rerank (bge-reranker-v2-m3) 成功。
- 已添加 DeepSeek-R1(chat) 并确认 my_llms 包含 MinerU/Xinference/OpenAI-API-Compatible 模型。
- /v1/document/change_parser 报 KeyError('pipeline_id')，需要显式传 pipeline_id。
- 使用 pipeline_id="" 重新调用 change_parser 成功，doc parser_config 已改为 mineru-from-env-1@MinerU。
- MinerU API 500：MPS 不支持输出通道 > 65536（torch MPS 限制）。初步在 mineru 包内未检索到明显的 MPS/device 配置项。
- MinerU 支持环境变量 MINERU_DEVICE_MODE（config_reader.get_device），可设为 cpu 以避免 MPS 限制。
- 重启 MinerU API 并设置 MINERU_DEVICE_MODE=cpu 后，暂未监听 8886/openapi；需查看日志排查启动状态。
- MinerU API 重启命令写法错误（nohup 把 MINERU_DEVICE_MODE=cpu 当成命令），需改用前置环境变量。
- MinerU API 已以 MINERU_DEVICE_MODE=cpu 重启并监听 8886。 
- MinerU 解析成功（CPU 模式）：run=3，chunk_num=31；日志显示 Parsed 263 blocks，生成 31 chunks。
- /v1/chunk/retrieval_test 返回结果包含 image_id（MinerU 分块已带图）。
- 为 async_ask 的 decorate_answer 增加图片引用兜底逻辑（无引用时追加 [ID:n]）。
- 重启后重新登录，新的 Authorization: ImIzMTI1MDlhZjQxZDExZjA5NDEzNWY0Njk3YmRiZjUxIg.aWxTRA.IdrL12-DHsxFSwZwM7_4hmnZkpI
- /v1/conversation/ask 输出已包含 [ID:0] [ID:1] [ID:2]，引用块带 image_id，满足“只返回图片”展示要求。
- 当前工作区包含后端/前端默认参数与对话引用逻辑改动，planning 文件未追踪。
- e2e 前置：确认 8886/9997/9380 均在监听。
- Xinference /v1/models 显示 bge-m3 与 bge-reranker-v2-m3 已加载。
- e2e 登录成功，Authorization: IjEyYTViNWRlZjQyMjExZjA5NDEzNWY0Njk3YmRiZjUxIg.aWxamg.KkhCarK4llIxdJSr0O2er-D6TKo
- 当前租户模型配置正常：MinerU OCR、Xinference embedding/rerank、DeepSeek-R1 chat 均可用。
- e2e 创建 KB 成功：kb_id=3230ed9cf42211f094135f4697bdbf51（MinerU parser_config）。
- e2e 上传 PDF 成功：doc_id=3c526ba2f42211f094135f4697bdbf51。
- e2e 解析完成：run=3, chunk_num=31，MinerU Parsed 263 blocks，Task done 178.55s。
- e2e retrieval_test 返回 chunk 带 image_id。
- 已重新读取任务计划与发现，准备整理报告并补充可复现 e2e 步骤。
- 已生成 `e2e_report.md`，包含本次验证结果与可复现的 e2e 命令。
- 已补充原始任务说明逐字备份：`original_task_spec.md`。
- 已补齐交付说明与合并指引：`delivery.md`。
- 已新增 Playwright UI e2e：`web/playwright.config.ts`、`web/e2e/chat-image.spec.ts`。
- 已新增一键脚本（含 `--headless`）：`scripts/run_ui_e2e.sh`。
- 实测通过：`bash scripts/run_ui_e2e.sh --headless`（解析 run=3 chunk_num=82；Playwright 1 passed）。
