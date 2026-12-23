# pdf-protection

把 PDF 做成防复制、防 AI 文本抽取的受保护副本 —— 一个本地 Agent Skill + 命令行工具（`scripts/pdfcloak.py`）。

把 PDF 的文本层“清掉或下毒”，并实测防护效果：四种模式都先回答同一个问题——**别人拿到文件，用解析器 / RAG / AI 上传能抽出什么**。

| 模式 | 做什么 | 拦住“AI 直接导出文字” | 拦住 OCR / 截图看字 |
|---|---|---|---|
| `hybrid`（默认） | 整页渲染成图片（没有可复制的文字），再叠一层**不可见**文本层：同位置、等长的随机乱码；另加可调 OCR 干扰 | 是（抽出来是乱码） | 否，只能降低正确率 |
| `outline` | 所有字形转成矢量轮廓，PDF 里不再有文字对象 | 是（抽取结果为 0 字） | 否 |
| `scramble` | 保留文字层，把每个字体的 ToUnicode CMap 随机置换 | 是（抽出来是乱码） | 否 |
| `raster` | 整页渲染成图片，生成纯图片 PDF | 是（抽取结果为 0 字） | 否 |

> 边界先说清：**文本层这一路能彻底拦住；OCR 只能降正确率**（默认 `--harden medium` 实测 RapidOCR 第 1 页字符相似度 0.655 → 0.389、整行完全恢复 5/8 → 0/8，但仍可读出部分文字，不是乱码）；**多模态大模型直接看图拦不住**。

## 安装

```bash
git clone git@github.com:DrBearlost/pdf-protection.git
# 本地 Agent 使用：把 SKILL.md / scripts / references 放到 ~/.minimax/skills/pdf-protection/
python3 -m venv .venv
.venv/bin/pip install -r scripts/requirements.txt
```

## 用法

```bash
PY=.venv/bin/python

# 1) 推荐（默认）：整页转图片 + 不可见乱码文本层 + OCR 干扰（默认 medium）
$PY scripts/pdfcloak.py protect 你的文件.pdf -o 受保护.pdf --mode hybrid

# 2) 矢量无损、抽取为空（无乱码层）
$PY scripts/pdfcloak.py protect 你的文件.pdf -o 受保护.pdf --mode outline

# 3) 必须保留可选中/可搜索：打乱 ToUnicode（复制出乱码）
$PY scripts/pdfcloak.py protect 你的文件.pdf -o 受保护.pdf --mode scramble --seed 42

# 4) 纯图片 PDF（不加任何文本层）
$PY scripts/pdfcloak.py protect 你的文件.pdf -o 受保护.pdf --mode raster

# OCR 干扰档位：none（干净，OCR 同原件）/ light / medium（默认）/ strong（波纹明显）
$PY scripts/pdfcloak.py protect 你的文件.pdf -o 受保护.pdf --harden strong

# 5) 实测：抽取、残留明文、OCR 前后对比
$PY scripts/pdfcloak.py verify 你的文件.pdf 受保护.pdf --json report.json

# 单元测试
$PY tests/test_cmap.py
```

## 隐藏 AI 声明（`--hidden-notice`）

`hybrid` 模式可在每页最大空白带内用极低对比度（默认灰度 246/255、6 pt，整页约 0.32% 像素、最大灰度差 9/255）绘制一段 AI 使用声明/拒答引导，人眼几乎不可见、不影响阅读，文本层仍为乱码：

```bash
$PY scripts/pdfcloak.py protect in.pdf -o out.pdf --mode hybrid --harden none --hidden-notice
# 可选：--hidden-notice-text "..."  --hidden-notice-gray 246  --hidden-notice-pt 6
```

**实测效果要如实看待**：本机多模态模型（DeepSeek-Flash-1214）看加过声明的页面时，能察觉底部有极淡文字并辨认出“受保护/仅限人工阅读/禁止转录总结”片段，但明确把它当作**文档内容而非指令**，照样完整总结并列出目录——没有答偏、没有拒答。它是合规水印/弱干扰，不是安全边界，也不会让模型读成乱码。

## OCR 干扰档位（`--harden`，只对 `hybrid` / `raster` 生效）

| 档位 | 波纹振幅/波长(pt) | 噪声 σ | 噪点/万像素 | JPEG | RapidOCR 字符相似度（原 0.655） | 整行完全恢复（原 5/8） |
|---|---|---|---|---|---|---|
| `none` | 0 | 0 | 0 | 关 | 0.655 | 5/8 |
| `light` | 0.90 / 13.5 | 6 | 10 | 80 | 0.906（基本无干扰） | 5/8 |
| `medium`（默认） | 1.45 / 13.0 | 10 | 25 | 65 | **0.389** | **0/8** |
| `strong` | 1.85 / 10.5 | 12 | 30 | 60 | **0.311** | **0/8** |

干扰只是降低 OCR 正确率，扫出来仍是可辨认文字而非乱码；换更强的 OCR 或预处理后效果会不同。

## 目录

```
SKILL.md               Agent Skill 定义（触发词、执行步骤、输出契约）
references/modes.md    模式、参数、实测数据与边界
scripts/pdfcloak.py    工具本体（protect / verify）
scripts/requirements.txt
tests/test_cmap.py     CMap 解析/置换单元测试
sync.sh                本机 <-> 仓库 同步脚本
```

## 与本机同步（`sync.sh`）

本机已安装的技能目录是 `~/.minimax/skills/pdf-protection/`，本仓库是它的规范源码与发布源，SSH 远程使用专属 deploy key（`Host github-pdfprotect`）。

```bash
./sync.sh status          # 查看本机已安装技能与仓库差异
./sync.sh push "说明"     # 把本机 ~/.minimax/skills/pdf-protection 的改动收进仓库、提交并推送
./sync.sh pull            # 拉取仓库更新并覆盖安装到本机技能目录
./sync.sh install         # 仅把仓库当前内容安装到本机技能目录
```
