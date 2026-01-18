# Findings & Decisions

## Requirements
- 仅解决当前 commit 上的问题，不改 commit 历史；最终提供合并该 commit 的指引
- 问题分三类：解析文档、分块（chunk）、问答结果不含图片
- 必须进行 e2e 验证，结果完全无问题
- 端口冲突直接终止冲突进程，不更换端口
- 不考虑 key 安全，允许明文配置
- 原始任务说明逐字备份见：`original_task_spec.md`

## Research Findings
- 测试 PDF：`/Users/jasonyu/Documents/shared/Local/ragflow 客户/知识产权部-知识库素材收集/4-友商专利分析报告/【专利情报】国内IVD行业新增授权专利公开情况-20250515.pdf`
- 测试问题：`一种封闭式核酸检测耗材及检测方法`，期望回答包含图片
- 解析器问题：
  - DeepDoc：存在幻觉、图片提取缺失、表格解析效果差
  - Naive / Docling / TCADP Parser：当前测试报错（可能配置问题）
  - MinerU：OCR 效果好，Gradio UI 可解析图片，但 RAGFlow 分块结果仍无图
- 解析方法体验：General ~ Laws 中 Manual 效果最好但仍有 chunk 不准
- 代码层面：`parser_config` 默认 `image_context_size=0`（api/db_models 与 document_service 默认值），可能导致图片上下文未被拼入 chunk
- `rag/nlp.attach_media_context()` 依赖 `image_context_size` 才会把图片片段加入上下文
- 多处响应字段支持 `img_id`/`image_id`（search、chunk_app、sdk/session 等），说明后端具备返回图片引用的管道
- `rag/flow/splitter/splitter.py`：仅当 `image_context_size` 或 `table_context_size` > 0 才会调用 `attach_media_context`，默认值为 0
- `splitter` 会从上游 `json_result` 读取 `img_id` 并通过 `id2image` 拉取图片，再用 `naive_merge_with_images` 合并并写回 `img_id`
- `api/db/services/document_service.py`：默认 `parser_config` 中 `image_context_size=0`；只有 `d["image"]` 存在时才会写入对象存储并生成 `img_id`
- `rag/nlp/search.py` 在检索结果中填充 `image_id = img_id`，说明检索链路支持传回图片引用
- `rag/app/naive.py` 与 `rag/app/manual.py`：`image_context_size` 默认 0，仅在 >0 时调用 `attach_media_context`
- PDF 使用 `tcadp/docling/mineru` 时强制 `chunk_token_num=0`（整段输出），可能影响后续分块/图片处理
- DeepDoc 解析器族（`deepdoc/parser/pdf_parser.py`、`docling_parser.py`、`mineru_parser.py`）具备图片裁剪/输出逻辑，但需要确认是否在上游结果中返回 `image` 或 `img_id`
- `deepdoc/parser/mineru_parser.py`：`_transfer_to_sections` 仅返回文本/表格/图片说明，不返回真实图片对象；即使 `return_images=True`，也未把 `img_path` 转为 `image` 字段
- `deepdoc/parser/pdf_parser.py`（DeepDoc）会在 `boxes` 里写入 `image`（裁剪后的图片对象），理论上可传递到分块链路
- `rag/app/naive.py` 中 `by_mineru` 依赖 `LLMBundle(LLMType.OCR)`；若 MinerU 未正确配置会直接返回 `None` 并回调错误
- 前端 `chunk-method-dialog` 将 `image_table_context_window` 写回 `image_context_size` / `table_context_size`；若未设置则可能为 0
- 前端 `markdown-content` 组件在引用块中检测 `image_id` 并渲染图片，说明 UI 支持图片显示；问题更可能在后端未返回 `image_id`
- 前端默认 `image_table_context_window=0`（`use-default-parser-values.ts`），导致 `image_context_size` 默认 0
- 前端图片展示依赖回答文本中的引用标记（`[ID:n]`），`ReferenceImageList` 通过该标记提取序号匹配图片
- `dialog_service.decorate_answer` 仅在 embedding 模型可用时自动插入 `[ID:n]` 引用；embedding 未配置会导致回答无引用进而无法展示图片
- 用户注册/登录需要客户端加密密码（`decrypt(req["password"])`）
- 密码加密使用 `api/utils/crypt.py` 的 `crypt()`（RSA 公钥在 `conf/public.pem`）
- API 路由前缀为 `/{API_VERSION}/{page_name}`，用户登录/注册路径为 `/v1/user/*`
- 登录响应在 `Authorization` 头返回用户 ID，可用于后续 API 认证
- `conf/service_conf.yaml` 当前仅配置 embedding 默认模型，未配置 chat/rerank/ocr（MinerU）等，可能导致解析器与问答链路报错
- `docker/service_conf.yaml.template` 也仅给出 embedding 默认示例，需在本地 `conf/service_conf.yaml` 补充 chat/rerank/ocr 配置
- LLM 工厂 `OpenAI-API-Compatible` 在保存时会追加 `___OpenAI-API` 后缀，说明可用该工厂接入 DeepSeek R1 兼容接口
- `common/settings.py` 读取 `user_default_llm` 并解析 `default_models`，可在 `conf/service_conf.yaml` 配置 chat/embedding/rerank/image2text 默认模型
- `LLMType` 包含 `ocr`，但 `user_default_llm` 目前仅解析 chat/embedding/rerank/asr/image2text，MinerU 可能需要在模型管理中单独配置
- `TenantLLMService.ensure_mineru_from_env` 支持通过环境变量自动创建 MinerU OCR 模型
- MinerU 可通过环境变量 `MINERU_APISERVER` 等自动注册（见 `MINERU_ENV_KEYS`）
- 文档示例 MinerU API 默认 `http://<host>:8886`；当前环境变量未设置
- `MinerUParser.check_installation` 要求 `MINERU_APISERVER` 且能访问 `/openapi.json`
- 当前未检测到 MinerU 服务进程或 8886 端口监听
- 当前未检测到 Xinference（9997）服务，embedding/rerank 需启动
- 已安装 Xinference 依赖，待启动服务并加载 bge-m3/bge-reranker-v2-m3
- Xinference 服务已启动，但尚未加载模型（/v1/models 为空）
- 已在 Xinference 中加载 `bge-m3` 与 `bge-reranker-v2-m3`
- 本地尚未生成 `.venv`，后续需执行 `uv sync` 安装依赖
- 默认 `image_context_size`/`table_context_size` 为 0 的位置包含：`api_utils.py`、`db_models.py`、`document_service.py`、前端默认值与测试配置
- 前端默认值分散在 `chunk-method-dialog`、`dataset-setting` 与 `agent/constant/pipeline` 中，均为 0
- 已将默认图片/表格上下文窗口提升为 256，提升图片召回概率
- 文档解析失败提示 `Model(bge-m3@Xinference) not authorized`，需要将 Xinference 模型授权给租户
- Xinference 当前未看到已启动模型（`/v1/models` 为空），可能启动失败或未注册
- Xinference 日志显示 bge-m3 / bge-reranker-v2-m3 不支持默认 engine=sentence_transformers，需要指定可用 engine
- bge-reranker-v2-m3 的 Xinference model_spec 支持 `pytorch`/`ggufv2` 格式
- Xinference registrations 显示 `bge-m3` 为可用 embedding 模型
- Xinference registrations 显示 `bge-reranker-v2-m3` 为可用 rerank 模型
- Xinference `/v1/embeddings` 对 `bge-m3` 仍返回 “model not found”，模型未真正就绪
- 安装 `FlagEmbedding` 后，Xinference 支持 bge-m3 / bge-reranker-v2-m3 的 engine 匹配（sentence_transformers/flag）
- 需重启 Xinference 服务才能生效；重启并加载模型后 `/v1/embeddings` 与 `/v1/rerank` 调用成功
- `conf/llm_factories.json` 定义了支持的 factory 名称与模型列表，配置时需使用其中的 factory
- 工厂名确认：`Xinference` 与 `MinerU` 在 `conf/llm_factories.json` 中存在
- `Xinference`/`MinerU` 在 factory 列表中无预置模型，需要在配置中显式指定模型名与 base_url
- 文档建议 Xinference base_url：`http://<host>:9997/v1`，rerank 使用 `http://<host>:9997/v1/rerank`
- `docker/docker-compose-base.yml` 通过 `.env` 注入端口，需确认与 `conf/service_conf.yaml` 一致
- 当前宿主机有其他容器在运行（含 MySQL/Redis 等），需避免端口冲突（5455/1200/9000/6379 目前未被占用）
- `pyproject.toml`/`uv.lock` 未包含 `docling` 依赖，Docling 解析器报错可能来自缺依赖
- 已安装 `docling` 依赖以修复 Docling 解析器缺包问题
- `/v1/llm/add_llm` 即使是 embedding/rerank 也要求提供 `max_tokens`，否则数据库报错
- `layout_recognize` 需要兼容 UI 值 `TCADP Parser`/`Naive`/`Plain Text`，否则会误走视觉模型分支

## Technical Decisions
| Decision | Rationale |
|---|---|
| 使用 planning-with-files 技能维护 task_plan/findings/progress | 任务步骤多、需要持续记录与复现 |

## Issues Encountered
| Issue | Resolution |
|---|---|
| skill-installer 默认分支为 main | 改用 `--ref master` 安装 planning-with-files |

## Resources
- LLM：OpenAI-Compatible `http://120.133.54.82:13000/v1`，模型 `DeepSeek-R1`
- Embedding：xinference 部署 `bge-m3`
- Reranker：xinference 部署 `bge-reranker-v2-m3`
- MinerU：本地 mac m1 max 64G 部署

## 2026-01-18 发现
- planning-with-files 技能已安装在 ~/.codex/skills/planning-with-files（重复安装报 Destination already exists）。
- session-catchup.py 在本机运行被 SIGKILL（Sandbox Signal 9）。

- 端口检查：9380 (ragflow) 与 9997 (xinference) 监听中；8886 (MinerU) 未监听。

- conf/service_conf.yaml 未设置 MINERU_*；当前 shell 环境无 MINERU_*。
- MinerU API 服务已启动并可访问：`http://localhost:8886/openapi.json`。默认 backend 显示为 `hybrid-auto-engine`（需与 RAGFlow 配置一致）。
- /v1/llm/my_llms 触发 MinerU env 自动注册，生成 OCR 模型名 `mineru-from-env-1`。
- MinerU 在设置 MINERU_DEVICE_MODE=cpu 后可成功解析该 PDF：Parsed 263 blocks，生成 31 chunks。
- MinerU 解析后的检索结果中包含 image_id 字段，说明图片已随 chunk 返回。
- async_ask 兜底引用生效：回答文本包含 [ID:n]，引用中带 image_id，可触发前端图片展示。
- MinerU API 在 MPS 上会报 "Output channels > 65536 not supported"；设置 `MINERU_DEVICE_MODE=cpu` 后可正常解析。

## 最新 e2e 验证补充
- 本次 e2e 复测 KB：`40fe64cef42411f094135f4697bdbf51`，DOC：`4cbc2936f42411f094135f4697bdbf51`。
- 文档解析完成：`run=3`，`chunk_num=82`，MinerU Parsed 263 blocks，Task done 192.16s。
- retrieval_test：返回 10 条 chunk，全部包含 `image_id`。
- conversation/ask：回答包含 `[ID:0] [ID:1] [ID:2]`；reference 中 12 条 chunk 均带 `image_id`。
- 已生成报告与可复现步骤：`e2e_report.md`。
- UI e2e（Playwright）已跑通：`bash scripts/run_ui_e2e.sh --headless`（页面可渲染 `img[src*="/v1/document/image/"]`）。
