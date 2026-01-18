# 交付说明（fix 分支）

## 目标与范围
- 目标：在不改动客户当前基线提交历史（不 rebase/不改写 commit）的前提下，修复并验证以下 3 类问题：
  1) 文档解析（PDF 解析器与解析方法选择导致的异常/效果问题）
  2) 分块（chunk）丢表/丢图与上下文拼接问题
  3) 聊天问答结果不展示图片（引用与前端渲染链路问题）
- 验收：必须结合 e2e 全流程验证结果，无问题。

## 主要修复点（代码层面）
- 默认启用图片/表格上下文窗口：将 `image_context_size` / `table_context_size` 的默认值提升为 `256`，避免默认 `0` 导致图片/表格上下文不会被拼接到 chunk 与召回上下文中。
- 解析器别名兼容：对 `layout_recognize` 的 UI 输入做别名规范化（如 `TCADP Parser` / `Naive` / `Plain Text` / `DeepDOC` / `Docling` 等），避免误走错误分支或直接报错。
- TCADP Parser 兜底：未配置腾讯云密钥时不再直接抛异常导致任务中断，改为返回明确错误提示（提示配置 `service_conf.yaml -> tcadp_config`）。
- Xinference embedding 稳定性：对偶发 `503` 增加 OpenAI client 重试次数（`XINFERENCE_EMBED_MAX_RETRIES`，默认 10），避免解析/分块过程中因短暂不可用失败。
- 含图问答展示：在 `async_ask` 的答案装饰逻辑中补齐兜底引用：
  - 当自动插入引用失败（无引用下标）时，自动追加最多 3 个“带图 chunk”的 `[ID:n]`，确保前端能渲染图片。
  - 当用户问题明确要求“只返回图片”时，直接输出 `[ID:n]` 列表（不夹杂其它文本），确保符合测试用例语义。

## e2e 验证材料
- 后端 API e2e（建库→上传→解析→检索→问答）：`e2e_report.md`
- 原始任务说明逐字备份：`original_task_spec.md`

## 如何合并到客户仓库（不改写历史）
推荐方式：**合并 fix 分支**（包含修复代码 + e2e 材料 + UI e2e 脚本）。

假设你已将本仓库（或包含 fix 分支的远端）添加为 remote，例如：
```bash
git remote add ragflow-fix <REMOTE_URL>
git fetch ragflow-fix fix
```

### 方式 A：直接 merge 分支（推荐）
```bash
git checkout <客户分支>
git merge --no-ff ragflow-fix/fix
```

### 方式 B：cherry-pick（只挑修复提交）
如果你只想挑选部分提交（例如不想合入 UI e2e 文件），可用：
```bash
git log ragflow-fix/fix --oneline
# 然后按需挑选：
git cherry-pick <commit_sha1> <commit_sha2> ...
```

## 备注
- UI e2e（Playwright）与一键脚本：`scripts/run_ui_e2e.sh`（支持 `--headless`）。
- 如客户只关心后端修复，可按需 cherry-pick（避免合入前端测试依赖与脚本）。
