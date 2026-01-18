# 任务计划：修复文档解析/分块/含图问答问题（ragflow 当前提交）

## 目标
在不更改现有提交的前提下，定位并修复解析、分块与问答含图问题，并完成 e2e 验证与交付说明。

## 当前阶段
完成

## 阶段

### 阶段 1：需求与现状盘点
- [x] 阅读 AGENTS.md 与 README.md
- [x] 读取技能安装指引并安装 planning-with-files
- [x] 汇总用户环境、测试数据、验收要求到 findings.md
- **状态：** completed

### 阶段 2：环境准备与复现
- [x] 核对本地服务配置（LLM / Embedding / Reranker / MinerU）
- [x] 导入指定 PDF 并复现 3 类问题
- **状态：** completed

### 阶段 3：定位与修复
- [x] 解析器报错原因排查（Naive/Docling/TCADP）
- [x] PDF 解析与分块丢图、表格问题定位
- [x] 问答结果不含图片问题定位
- **状态：** completed

### 阶段 4：验证
- [x] 按用户给定问题进行 e2e 验证
- [x] 记录关键日志、截图或结果
- **状态：** completed

### 阶段 5：交付
- [x] 汇总改动与原因（delivery.md）
- [x] 输出合并指引（delivery.md）
- [x] 输出 e2e 报告与可复现步骤（e2e_report.md）
- [x] 提供可运行的 UI e2e（Playwright）与一键脚本（scripts/run_ui_e2e.sh）
- **状态：** completed

## 决策记录
| 决策 | 理由 |
|---|---|
| 使用 skill-installer 安装 planning-with-files（ref=master） | 脚本默认 main 分支导致失败，改为 master 成功 |

## 错误记录
| 错误 | 解决方式 |
|---|---|
| install-skill-from-github 默认 ref=main 导致 git clone 失败 | 改用 `--ref master` 重新安装 |
| `rg --files -g '*mineru*' /Users/jasonyu` 超时且遇到权限错误 | 仅在仓库与已知路径内查找 MinerU |
| `docker compose -f docker/docker-compose-base.yml up -d` 超时（拉取镜像中） | 改为检查容器状态并必要时重试 |
| `docker compose -f docker/docker-compose-base.yml pull` 超时 | 计划改为逐个 `docker pull` 拉取镜像 |
| `docker pull mysql:8.0.39` 超时 | 检查镜像是否已部分拉取，必要时重试或改用镜像源 |
| `docker pull valkey/valkey:8` 超时 | 使用本地 `redis:8` 镜像重打标签 |
| 启动后端提示 `jemalloc` 不存在 | 计划安装 jemalloc 或调整启动方式 |
| 启动后端失败：缺少 NLTK 资源 `punkt_tab` | 下载 NLTK 资源后重启 |
| 启动后端失败：缺少 NLTK 资源 `wordnet` | 下载 `wordnet` 后重启 |
| e2e 脚本执行超时（上传/解析/轮询） | 拆分步骤并单独轮询解析状态 |
| `xinference engine -n bge-m3` 报错（AttributeError） | 改为列出 registrations/cached 获取可用模型名 |
| `session-catchup.py` 执行被系统终止（Signal 9） | 记录错误并继续手动恢复上下文 |
| `docker/launch_backend_service.sh` 启动进程被 SIGKILL | 改为 `uv run` 启动后端与 task_executor |
| `/v1/llm/add_llm` 报 “Column 'max_tokens' cannot be null” | 增加 `max_tokens` 字段后成功 |
| `uv pip install "mineru[core]"` 报 Python 3.9 不满足 | 改为使用项目 .venv（Python 3.12）安装 |
| 轮询文档状态脚本报 `TypeError: ... header value None` | 导出 AUTH/KB_ID/DOC_ID 环境变量后重试 |
| 文档解析失败：`Model(bge-m3@Xinference) not authorized` | 为当前租户补充 Xinference embedding/rerank 模型配置 |
| `/v1/document/change_parser` 返回 KeyError('pipeline_id') | 追加传参 `pipeline_id`（空字符串）后重试 |
| 重启 MinerU API 时 `nohup MINERU_DEVICE_MODE=cpu ...` 报 “No such file or directory” | 使用 `MINERU_DEVICE_MODE=cpu nohup ...` 正确设置环境变量 |
| MinerU API 500：MPS 不支持 Output channels > 65536 | 设置 `MINERU_DEVICE_MODE=cpu` 后解析成功 |

## Errors Encountered (2026-01-18)
| Error | Attempt | Resolution |
| --- | --- | --- |
| session-catchup.py 被 SIGKILL (Signal 9) | 1 | 改为手动读取/更新计划文件 |
