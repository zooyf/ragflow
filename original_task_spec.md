# 原始任务说明（用户提供）

链接：`https://github.com/OthmanAdi/planning-with-files/blob/master/.codex/INSTALL.md`

使用这个 skills，添加到用户目录。

使用这个 skills 完成以下任务：

## 背景
客户的 regflow 是当前的 commit，所以不要改 commit，而是要解决这个 commit 上的问题。然后我们会最终告诉客户，怎么去 merge 这个 commit。

## 问题
当前有三大类问题，主要集中在：
1. 解析文档
2. chunk
3. 问答内容不包含图片（不知道是不是我测试方法有误）

### 解析文档的问题有三方面

#### 1. 解析器

##### 1.1 解析方法
内置：我试了适合 PDF 的从 General 到 Laws，其中效果最好的是 Manual，但是也会有一点 chunk 不准。

##### 1.2 PDF 解析器

DeepDoc
  - (a) 存在幻觉问题
  - (b) 无法提取图片
  - (c) 表格解析效果不佳（这里指的是使用 PDF 的 DeepDoc 解析器）

其他内置解析器报错
  - 包括 Naive、Docling 以及 TCADP Parser 都会报错。
  - 目前不确定是否是因为我没有配置好导致的这些报错。

MinerU
  - MinerU 的 OCR 识别效果非常好，我试了 MinerU 的 Gradio Web 端，图片也都是可以解析到的。
  - 有可能是 RAGFlow 的 chunk 方法有问题，导致关于 MinerU 的 chunk 结果里依然没有图片。而 MinerU，我测试了它的 Web UI，在 Gradio 上面显示是正常的。

#### 2. chunk
Chunk 的问题主要在一个方面，上面提到了就是使用 General Models 处理 PDF 时会有各种问题。

比如：
1. 有的解析不了表格
2. 有的会把图片丢掉

#### 3. 回答内容
DeepDoc 的解析结果（chunk）中虽然包含图片，但是在聊天模块使用这个知识库，提问：一种封闭式核酸检测耗材及检测方法，返回的结果内容里也是没有图片。

## 环境要求

### 测试数据
PDF 文档：`/Users/jasonyu/Documents/shared/Local/ragflow 客户/知识产权部-知识库素材收集/4-友商专利分析报告/【专利情报】国内IVD行业新增授权专利公开情况-20250515.pdf`

测试问题：一种封闭式核酸检测耗材及检测方法，只返回内容里的图片

使用聊天模块（见截图）

### 环境
不需要考虑 key 安全的问题，放开用

LLM：OpenAI-Compatible
- base url: `http://120.133.54.82:13000/v1`
- api key: `sk-jm4ARExgGnSqIIr891Ae07D8B66e4006A9Fb3f1c64115874`
- model: `DeepSeek-R1`

MinerU：在我的环境里部署就部署一套（mac m1 max 64G）

Embedding：使用 xinference 部署 `bge-m3`

ReRanker：xinference 部署 `bge-reranker-v2-m3`

都本地部署，包括 ragflow

如果有端口冲突，直接干掉即可不要换端口

## 验证
必须结合 e2e 验证结果完全没有问题

## 要求
全自动开始任务，我不再进行任何补充

