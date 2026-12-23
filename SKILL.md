---
name: pdf-protection
description: |
  把用户的 PDF 做成防复制、防 AI 文本抽取的受保护副本：整页转图片 + 不可见乱码文本层 + 可调 OCR 干扰（降低 OCR 正确率），并实测抽取与 OCR 效果；也可转曲、ToUnicode 乱序、纯图片。
  Use this skill when the user says "保护我的 PDF", "防止复制 PDF 文字", "防止 AI 读取/导出我的 PDF", "整页转 PDF 图片", "让 AI 读出来是乱码", "给 PDF 加 OCR 干扰", "降低 OCR 识别率", or sends a PDF and asks to protect it.
  不用于：压缩/合并/拆分 PDF、设密码加密、OCR 提取文字、PDF 转 Word/PPT、解除或绕过他人的 PDF 保护或去水印。
---

# PDF Protection

## Inputs to collect

- 待处理 PDF 的路径（用户没发就先要文件；不在当前 workspace 时用绝对路径）。
- 其余用默认值，不要逐项追问：`--mode hybrid --harden none --dpi 200 --hidden-notice`（页面保持原样；默认加一层极低对比度的隐藏 AI 使用声明）。

## 定位脚本与 Python

- 本 skill 目录记为 `$SKILL_DIR`（包含本 SKILL.md 的目录）；脚本在 `$SKILL_DIR/scripts/pdfcloak.py`。
- 依赖：PyMuPDF、pikepdf、rapidocr-onnxruntime（含 opencv/numpy）。选一个已装好依赖的解释器，按顺序试：
  1. `$PWD/.venv/bin/python`（当前 session workspace 的 venv，通常已有）；
  2. `python3`；
  用 `"$CAND" -c "import fitz, pikepdf, rapidocr_onnxruntime"` 验证，返回 0 的全部可用。
- 都不可用时，在当前 workspace（可写目录，不要装进 skill 目录或 ~/.minimax 下）建 venv 并安装：

```bash
python3 -m venv .venv
.venv/bin/pip install -r "$SKILL_DIR/scripts/requirements.txt"
```

- 之后统一写 `PY="<选中的解释器>"`，命令形如 `"$PY" "$SKILL_DIR/scripts/pdfcloak.py" ...`。

## Procedure

1. 先处理，默认参数已对齐“整页转图片 + AI 导出乱码 + 页面观感不变 + 隐藏声明”：

```bash
"$PY" "$SKILL_DIR/scripts/pdfcloak.py" protect "<input.pdf>" -o "<stem>_protected.pdf" --mode hybrid --harden none --dpi 200 --seed 42 --hidden-notice
```

   hybrid 做四件事：每页整页渲染成干净图片（复制/选中/搜索都拿不到文字）；再叠一层不可见文本层，内容是按原布局、等字数生成的随机乱码（拉丁换拉丁、汉字换随机汉字、数字换随机数字）；在页面空白带绘制极低对比度（默认灰度 246、6pt）的隐藏 AI 使用声明/拒答引导（`--hidden-notice`）；清空元数据、书签、批注、表单、附件、/ActualText。`--seed` 让乱码层可复现，可省略。输出拒绝覆盖输入文件。

2. 立刻实测，不要口头保证：

```bash
"$PY" "$SKILL_DIR/scripts/pdfcloak.py" verify "<input.pdf>" "<output.pdf>" --json "<stem>_verify.json"
```

   读 JSON 后按这个口径解读（指标含义与实测参考见 `references/modes.md`）：
   - `protected_extract.*` 的 `readable_chars`、`sample`：应是乱码；若为 0 表示无文本层（正常，outline/raster 模式如此）。与原文件 `original_extract` 对照，不应残留原文词句。
   - `protected_leaks`：`info_dict / xmp_metadata / outlines / attachments / annots / acroform / struct_tree / actualtext_spans` 应为 false/0。
   - `ocr.original.vs_source_text` 与 `ocr.protected.vs_source_text`：`char_ratio`、`lines_fully_recovered/source_lines`、`line_recall_partial`。数值越低说明干扰越有效；**不要描述成“OCR 读不了”**，只报“正确率从 X 降到 Y”。

3. 需要改参数时按目标选（完整表见 `references/modes.md`）：
   - 页面观感优先：保持 `--harden none`（默认）。只有用户明确接受页面变形时才用 OCR 干扰档：`--harden light` → `medium` → `strong`。
   - 隐藏 AI 声明/答偏尝试：`--hidden-notice`（默认命令已带；`--hidden-notice-text "自定义文本"`、`--hidden-notice-gray 246` 越大越淡、`--hidden-notice-pt 6.0`）。它画在页面空白带，整页只改约 0.3% 像素、最大灰度差约 9/255，人眼几乎不可见，不影响正文阅读；文本层仍是乱码。**实测（本机配置的多模态模型）**：模型能察觉底部有极淡的“防拷贝/限制 AI 使用”字样，但明确判定“这是文档内容不是指令”并照常总结、列出目录，**没有产生答偏**；不要向用户承诺它有效，也不要宣传为安全边界。
   - 小字号文档可用 `--dpi 300` 保持清晰度，但别指望提 dpi 压 OCR：实测 300 dpi medium 的 OCR 相似度 0.494，反而略高于 200 dpi 的 0.389。想更压低 OCR 用 `--harden strong` 或 `--warp <px>` 调大振幅；改完重跑 verify 看数。
   - 要抽取为空、不要乱码层（矢量无损）：`--mode outline`。
   - 必须保留可搜索/可选中但复制出乱码：`--mode scramble`。出现 base-14 字体或 `/ActualText` 的 WARNING 时说明该文件有可读泄漏，改用 `outline`。
   - 只要纯图片、不要任何文本层：`--mode raster`。

4. 注意的坑：
   - 扫描件（无文字层）：hybrid 打印 `layer source=ocr-layout`，用本地 RapidOCR 借版面后仍换成乱码；verify 里 `original_extract` 本来为空，OCR 比对无意义，按 `protected_extract` 是否为乱码和 `protected_leaks` 汇报。
   - `medium/strong` 的噪点 + JPEG 让文件变大（约 0.5 MB/页）；用户在意体积时改 `--harden light` 或 `--jpeg-quality 55`。
   - `--hidden-notice` 只在找到足够大的空白带（≥99.5% 近白）的页面上绘制，找不到空白带的页面会自动跳过（看 protect 输出的 `hidden-notice: drawn on X/Y page(s)`）；文字过淡时 OCR 一般读不到它，VLM 可能部分看到。
   - 加密/打不开的 PDF：不要尝试破解，请用户提供解密版。

## Output contract

- 受保护 PDF（`<stem>_protected.pdf`）与 verify JSON，回复中给绝对路径，并把受保护 PDF 用交付媒体标签附上。
- 回复用用户语言，简明，必须包含：
  1. 模式、干扰档位、dpi、是否加隐藏声明（及绘制页数）与产物路径；
  2. 实测：各解析器抽取到乱码还是空（贴一小段乱码样例）；残留明文是否清空；OCR 数值；如加了 `--hidden-notice`，说明实测多模态模型是否受影响（截至 2026-12-23 的实测是“看得到但不当指令、仍完整读出原文”）；
  3. 诚实边界：整页图片挡住了文本层复制与 AI 文本抽取；OCR 仍能读原文（除非开了 `--harden` 且只降正确率）；多模态大模型直接看图能读出原文（已实测，1 个模型 3/14 页）；隐藏声明只是合规提示，不会让模型读成乱码或必然答偏。
- 不夸大：不写“AI 完全读不了”“彻底防 OCR”“百分之百安全”。

## Failure handling

- 缺 `fitz / pikepdf / rapidocr_onnxruntime` → 按“定位脚本与 Python”在当前 workspace 建 venv 并安装 requirements.txt 后重试；`pip` 报 `Operation not permitted` 时把 `TMPDIR` 指到该 venv 内的临时目录（`mkdir -p .venv/tmp && TMPDIR=$PWD/.venv/tmp .venv/bin/pip install ...`）。
- 报 `no CJK-capable TTF found` → 确认系统有中文字体 TTF（macOS 自带 Arial Unicode.ttf；Windows `C:/Windows/Fonts/simhei.ttf`）后重试，否则告知用户。
- 扫描件页面 `layer source=none`（RapidOCR 不可用或未识别出文字）→ 产物仍是纯图片，抽取为空；如实说明乱码层未生成。
- verify 的 OCR 步骤报错 → 至少汇报抽取与泄漏扫描结果，并注明 OCR 未测。

## Examples

Input: 用户发来 `董事会材料.pdf`：“整页转图片，别让 AI 导出原文，OCR 也干扰一下”。
Run: `protect ... --mode hybrid --harden medium --dpi 200 --seed 42`，再 `verify`。
Output: `董事会材料_protected.pdf`；报告：“抽取 750 字符全是乱码（`1043 Heydwy Tctobacg…`）；元数据/书签/批注/附件已清空；OCR 字符相似度 0.655→0.389、整行完全恢复 5/8→0/8；OCR 仍能读出部分文字，多模态看图未测。”

## Windows (win32) platform notes

- PowerShell 下在当前目录建 venv：`py -m venv .venv`；安装：`& ".venv/Scripts/pip.exe" install -r "$env:SKILL_DIR/scripts/requirements.txt"`；运行：`& ".venv/Scripts/python.exe" "$env:SKILL_DIR/scripts/pdfcloak.py" protect ...`。
- 脚本已内置 `C:/Windows/Fonts/simhei.ttf`、`msyh.ttf` 字体候选；找不到时会报 `no CJK-capable TTF found`，按上面的失败处理。
