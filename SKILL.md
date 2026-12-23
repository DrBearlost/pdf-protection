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
- 其余用默认值，不要逐项追问：`--mode hybrid --harden medium --dpi 200`。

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

1. 先处理，默认参数已对齐“整页转图片 + AI 导出乱码 + OCR 干扰”：

```bash
"$PY" "$SKILL_DIR/scripts/pdfcloak.py" protect "<input.pdf>" -o "<stem>_protected.pdf" --mode hybrid --harden medium --dpi 200 --seed 42
```

   hybrid 做三件事：每页整页渲染成图片（复制/选中/搜索都拿不到文字）；再叠一层不可见文本层，内容是按原布局、等字数生成的随机乱码（拉丁换拉丁、汉字换随机汉字、数字换随机数字）；清空元数据、书签、批注、表单、附件、/ActualText。`--seed` 让乱码层可复现，可省略。输出拒绝覆盖输入文件。

2. 立刻实测，不要口头保证：

```bash
"$PY" "$SKILL_DIR/scripts/pdfcloak.py" verify "<input.pdf>" "<output.pdf>" --json "<stem>_verify.json"
```

   读 JSON 后按这个口径解读（指标含义与实测参考见 `references/modes.md`）：
   - `protected_extract.*` 的 `readable_chars`、`sample`：应是乱码；若为 0 表示无文本层（正常，outline/raster 模式如此）。与原文件 `original_extract` 对照，不应残留原文词句。
   - `protected_leaks`：`info_dict / xmp_metadata / outlines / attachments / annots / acroform / struct_tree / actualtext_spans` 应为 false/0。
   - `ocr.original.vs_source_text` 与 `ocr.protected.vs_source_text`：`char_ratio`、`lines_fully_recovered/source_lines`、`line_recall_partial`。数值越低说明干扰越有效；**不要描述成“OCR 读不了”**，只报“正确率从 X 降到 Y”。

3. 需要改参数时按目标选（完整表见 `references/modes.md`）：
   - OCR 干扰档：`--harden light`（轻微）→ `medium`（默认，纸张波纹感，仍可读）→ `strong`（波纹明显、中文较难读）→ `none`（干净扫描件，OCR 与原件一致）。
   - 小字号文档可用 `--dpi 300` 保持清晰度，但别指望提 dpi 压 OCR：实测 300 dpi medium 的 OCR 相似度 0.494，反而略高于 200 dpi 的 0.389。想更压低 OCR 用 `--harden strong` 或 `--warp <px>` 调大振幅；改完重跑 verify 看数。
   - 要抽取为空、不要乱码层（矢量无损）：`--mode outline`。
   - 必须保留可搜索/可选中但复制出乱码：`--mode scramble`。出现 base-14 字体或 `/ActualText` 的 WARNING 时说明该文件有可读泄漏，改用 `outline`。
   - 只要纯图片、不要任何文本层：`--mode raster`。

4. 注意的坑：
   - 扫描件（无文字层）：hybrid 打印 `layer source=ocr-layout`，用本地 RapidOCR 借版面后仍换成乱码；verify 里 `original_extract` 本来为空，OCR 比对无意义，按 `protected_extract` 是否为乱码和 `protected_leaks` 汇报。
   - `medium/strong` 的噪点 + JPEG 让文件变大（约 0.5 MB/页）；用户在意体积时改 `--harden light` 或 `--jpeg-quality 55`。
   - 加密/打不开的 PDF：不要尝试破解，请用户提供解密版。

## Output contract

- 受保护 PDF（`<stem>_protected.pdf`）与 verify JSON，回复中给绝对路径，并把受保护 PDF 用交付媒体标签附上。
- 回复用用户语言，简明，必须包含：
  1. 模式、干扰档位、dpi 与产物路径；
  2. 实测：各解析器抽取到乱码还是空（贴一小段乱码样例）；残留明文是否清空；OCR 干扰前后的字符相似度与整行恢复数；
  3. 诚实边界：整页图片挡住了文本层复制与 AI 文本抽取；OCR 正确率被降低但没归零；多模态大模型直接看图可能仍读出原文（未测就写未测）。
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
