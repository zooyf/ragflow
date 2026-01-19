#
#  Copyright 2025 The InfiniFlow Authors. All Rights Reserved.
#
#  Licensed under the Apache License, Version 2.0 (the "License");
#  you may not use this file except in compliance with the License.
#  You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
#  Unless required by applicable law or agreed to in writing, software
#  distributed under the License is distributed on an "AS IS" BASIS,
#  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
#  See the License for the specific language governing permissions and
#  limitations under the License.
#

import re
from bisect import bisect_right
from dataclasses import dataclass
from pathlib import Path
from statistics import median

from common.parser_config_utils import normalize_layout_recognizer
from rag.nlp import rag_tokenizer, tokenize_chunks, tokenize_table


_TITLE_PATTERNS = [
    re.compile(r"^\s*\d{1,3}[、.．]\s*\S"),
    re.compile(r"^\s*[一二三四五六七八九十百]+[、.．]\s*\S"),
    re.compile(r"^\s*第[一二三四五六七八九十百0-9]+[章节条]\S*"),
]

_LINE_TAG_PATTERN = re.compile(r"@@(?P<pn>[0-9-]+)\t(?P<x0>[0-9.]+)\t(?P<x1>[0-9.]+)\t(?P<top>[0-9.]+)\t(?P<bottom>[0-9.]+)##")
_LINE_TAG_STRIPPER = re.compile(r"@@[0-9-]+\t[0-9.\t]+##")

_CATEGORY_TITLE_PATTERN = re.compile(r"^\s*(?P<num>\d{1,3})[、.．]\s*(?P<name>.+?类)\s*$")
_PUBNO_PATTERN = re.compile(r"CN\d{6,}[A-Z0-9]*")


@dataclass(frozen=True)
class _Section:
    text: str
    pos: str
    clean_text: str
    page: int | None
    left: float | None
    right: float | None
    top: float | None
    bottom: float | None
    idx: int


def _strip_line_tags(text: str) -> str:
    return _LINE_TAG_STRIPPER.sub("", text or "")


def _extract_line_tag(text: str) -> tuple[int | None, float | None, float | None, float | None, float | None]:
    if not text:
        return None, None, None, None, None
    match = _LINE_TAG_PATTERN.search(text)
    if not match:
        return None, None, None, None, None

    pn_raw = (match.group("pn") or "").split("-")
    try:
        page = int(pn_raw[0]) if pn_raw and pn_raw[0] else None
    except Exception:
        page = None
    try:
        left = float(match.group("x0"))
    except Exception:
        left = None
    try:
        right = float(match.group("x1"))
    except Exception:
        right = None
    try:
        top = float(match.group("top"))
    except Exception:
        top = None
    try:
        bottom = float(match.group("bottom"))
    except Exception:
        bottom = None
    return page, left, right, top, bottom


def _split_section(sec) -> tuple[str, str]:
    if isinstance(sec, str):
        return sec, ""
    if isinstance(sec, (tuple, list)) and sec:
        text_val = sec[0]
        text = text_val if isinstance(text_val, str) else str(text_val)
        pos = ""
        for v in reversed(sec[1:]):
            if isinstance(v, str) and "@@" in v and "##" in v:
                pos = v
                break
        return text, pos
    return "", ""


def _split_preface_by_gaps(items: list[_Section]) -> list[list[_Section]]:
    if not items:
        return []
    heights = []
    for it in items:
        if it.top is None or it.bottom is None:
            continue
        if it.bottom > it.top:
            heights.append(it.bottom - it.top)
    if not heights:
        return [items]

    gap_threshold = max(32.0, float(median(heights)) * 2.5)
    groups: list[list[_Section]] = []
    buf: list[_Section] = []
    prev_bottom: float | None = None
    prev_page: int | None = None

    for it in items:
        if not buf:
            buf.append(it)
            prev_bottom = it.bottom
            prev_page = it.page
            continue

        if it.page is not None and prev_page is not None and it.page != prev_page:
            groups.append(buf)
            buf = [it]
            prev_bottom = it.bottom
            prev_page = it.page
            continue

        if prev_bottom is not None and it.top is not None:
            gap = it.top - prev_bottom
            if gap > gap_threshold:
                groups.append(buf)
                buf = [it]
                prev_bottom = it.bottom
                prev_page = it.page
                continue

        buf.append(it)
        if it.bottom is not None:
            prev_bottom = it.bottom
        if it.page is not None:
            prev_page = it.page

    if buf:
        groups.append(buf)
    return groups


def _is_title_line(text: str) -> bool:
    if not text:
        return False
    t = text.strip()
    if not t:
        return False
    if any(p.search(t) for p in _TITLE_PATTERNS):
        if len(t) <= 80:
            return True
        # MinerU 有时会把“标题 + 链接/公开号/摘要字段”拼在同一行，导致标题行很长。
        # 若仍按长度阈值判定，会把多个条目合并到同一 chunk，进而导致检索/只返图选图错乱。
        if re.search(r"CN\d{4,}", t) or any(k in t for k in ("链接到", "申请日", "公开", "申请人", "摘要", "标题")):
            return True
    return False


def _normalize_outlined_chunks(chunks: list[dict], *, eng: bool = False) -> list[dict]:
    """
    Outlined 分片后处理：
    - 目录表（方法类/试剂类/仪器耗材类）仅保留“分类标题 + <table>...”，避免被条目正文污染。
    - 分类标题（如“2、试剂类”）与紧随的目录表合并为一个 chunk。
    - 删除“FAILED TO PARSE TABLE”这类伪表格块（无有效表格且无图）。
    - 图片 chunk 的文本统一对齐到其所属条目文本，避免错配/重复。
    """

    if not chunks:
        return chunks

    def _get_text(ck: dict) -> str:
        val = ck.get("content_with_weight")
        if isinstance(val, str):
            return val
        val = ck.get("text")
        return val if isinstance(val, str) else ""

    def _set_text(ck: dict, text: str) -> None:
        if "content_with_weight" in ck:
            ck["content_with_weight"] = text
        else:
            ck["content_with_weight"] = text
        if "content_ltks" in ck:
            ck["content_ltks"] = rag_tokenizer.tokenize(text)
        if "content_sm_ltks" in ck:
            ck["content_sm_ltks"] = rag_tokenizer.fine_grained_tokenize(ck.get("content_ltks") or rag_tokenizer.tokenize(text))

    def _doc_type(ck: dict) -> str:
        return str(ck.get("doc_type_kwd") or "").strip().lower()

    def _is_text_chunk(ck: dict) -> bool:
        return _doc_type(ck) == ""

    def _is_table_chunk(ck: dict) -> bool:
        return _doc_type(ck) == "table"

    def _is_image_chunk(ck: dict) -> bool:
        return _doc_type(ck) == "image"

    def _pos_key(ck: dict) -> tuple[int, float, float]:
        poss = ck.get("position_int") or []
        if poss and isinstance(poss, (list, tuple)):
            first = poss[0]
            if isinstance(first, (list, tuple)) and len(first) >= 4:
                try:
                    pn = int(first[0])
                except Exception:
                    pn = 10**9
                try:
                    left = float(first[1])
                except Exception:
                    left = 10**9
                try:
                    top = float(first[3])
                except Exception:
                    top = 10**9
                return pn, top, left

        pn = (ck.get("page_num_int") or [10**9])[0]
        top = (ck.get("top_int") or [10**9])[0]
        return int(pn) if pn is not None else 10**9, float(top) if top is not None else 10**9, 10**9

    chunks.sort(key=_pos_key)

    category_titles: dict[str, str] = {}
    category_nums: set[int] = set()
    for ck in chunks:
        if not _is_text_chunk(ck):
            continue
        text = _get_text(ck).strip()
        match = _CATEGORY_TITLE_PATTERN.match(text)
        if not match:
            continue
        try:
            num = int(match.group("num"))
        except Exception:
            continue
        name = (match.group("name") or "").strip()
        if not name:
            continue
        category_titles[name] = text
        category_nums.add(num)

    def _is_failed_table(ck: dict) -> bool:
        if not _is_table_chunk(ck):
            return False
        text = _get_text(ck)
        if not isinstance(text, str) or not text.strip():
            return True
        if "FAILED TO PARSE TABLE" not in text:
            return False
        # 有图片时 tokenize_table 通常会把它改成 image chunk；这里保守：无图才删。
        return ck.get("image") is None

    def _infer_category_title(table_html: str) -> str | None:
        if not table_html:
            return None
        # 仅针对目录表：包含“类型/公开号/标题”表头
        head = table_html[:600]
        if not ("类型" in head and "公开号" in head and "标题" in head):
            return None

        if "方法类" in table_html:
            return "1、方法类"
        # 若 PDF 中缺失分类标题行，也尽量补齐（数字无法可靠推断时，退化为“X类”）
        if "试剂类" in table_html:
            return next((t for name, t in category_titles.items() if "试剂类" in name), "试剂类")
        if "仪器耗材类" in table_html:
            return next((t for name, t in category_titles.items() if "仪器耗材类" in name), "仪器耗材类")
        return None

    def _normalize_table_text(text: str, heading: str | None) -> str:
        if not text:
            return text
        if "<table" not in text:
            return text
        pos = text.find("<table")
        table_raw = text[pos:].strip()
        # 目录表场景：MinerU 有时会把分类标题重复拼到 </table> 后，导致“标题前后都出现一次”。
        # 对包含“类型/公开号/标题”表头的目录表，截断到首个 </table>，避免尾部冗余。
        table_html = table_raw
        head = table_raw[:600]
        is_catalog = ("类型" in head and "公开号" in head and "标题" in head)
        if is_catalog:
            end = table_raw.lower().find("</table>")
            if end >= 0:
                table_html = table_raw[: end + len("</table>")].strip()

        if heading:
            return f"{heading}\n{table_html}".strip()

        # prefix 里若只有分类标题则保留，否则丢弃（避免把条目正文拼进目录表）
        prefix = text[:pos].strip()
        match = _CATEGORY_TITLE_PATTERN.match(prefix)
        if match:
            return f"{prefix}\n{table_html}".strip()

        inferred = _infer_category_title(table_html)
        if inferred:
            return f"{inferred}\n{table_html}".strip()
        return table_html

    normalized: list[dict] = []
    i = 0
    while i < len(chunks):
        ck = chunks[i]

        if _is_failed_table(ck):
            i += 1
            continue

        if _is_text_chunk(ck):
            text = _get_text(ck).strip()
            match = _CATEGORY_TITLE_PATTERN.match(text)
            if match and i + 1 < len(chunks) and _is_table_chunk(chunks[i + 1]):
                nxt = chunks[i + 1]
                pn1, top1, _ = _pos_key(ck)
                pn2, top2, _ = _pos_key(nxt)
                # 同页且相近：把分类标题并入目录表
                if pn1 == pn2 and (top2 - top1) <= 160:
                    new_text = _normalize_table_text(_get_text(nxt), text)
                    _set_text(nxt, new_text)
                    normalized.append(nxt)
                    i += 2
                    continue

            normalized.append(ck)
            i += 1
            continue

        if _is_table_chunk(ck):
            new_text = _normalize_table_text(_get_text(ck), None)
            if new_text != _get_text(ck):
                _set_text(ck, new_text)
            normalized.append(ck)
            i += 1
            continue

        normalized.append(ck)
        i += 1

    chunks[:] = normalized
    chunks.sort(key=_pos_key)

    def _norm_title(text: str) -> str:
        t = (text or "").strip()
        if not t:
            return ""
        t = re.sub(r"\s+", "", t)
        t = t.replace("…", "").replace("...", "")
        return t

    def _extract_catalog_title_pubno_map() -> dict[str, str]:
        row_re = re.compile(r"<tr[^>]*>(.*?)</tr>", re.IGNORECASE | re.DOTALL)
        cell_re = re.compile(r"<td[^>]*>(.*?)</td>", re.IGNORECASE | re.DOTALL)
        mapping: dict[str, str] = {}
        for ck in chunks:
            if not _is_table_chunk(ck):
                continue
            text = _get_text(ck)
            if not isinstance(text, str) or "<table" not in text:
                continue
            head = text[:800]
            if not ("类型" in head and "公开号" in head and "标题" in head):
                continue
            for row in row_re.findall(text):
                cells = cell_re.findall(row)
                if not cells:
                    continue
                cell_texts = [re.sub(r"<[^>]+>", "", c).replace("&nbsp;", " ").strip() for c in cells]
                pubno = None
                for c in cell_texts:
                    m = _PUBNO_PATTERN.search(c)
                    if m:
                        pubno = m.group(0)
                        break
                if not pubno:
                    continue
                title = (cell_texts[-1] or "").strip()
                if not title or "标题" in title:
                    continue
                key = _norm_title(title)
                if key and key not in mapping:
                    mapping[key] = pubno
        return mapping

    catalog_title_pubno = _extract_catalog_title_pubno_map()

    def _best_pubno_for_title(title: str) -> str | None:
        key = _norm_title(title)
        if not key or not catalog_title_pubno:
            return None
        if key in catalog_title_pubno:
            return catalog_title_pubno[key]
        # 兜底：允许“标题互为包含”，但只接受唯一命中，避免误配
        candidates = []
        for k, pub in catalog_title_pubno.items():
            if k in key or key in k:
                candidates.append(pub)
        candidates = list(dict.fromkeys(candidates))
        if len(candidates) == 1:
            return candidates[0]
        return None

    if catalog_title_pubno:
        for ck in chunks:
            if not _is_text_chunk(ck):
                continue
            text = _get_text(ck)
            if not isinstance(text, str) or not text.strip():
                continue
            # 条目文本缺少“链接到 incoPat/公开号”时，从目录表补齐（避免后续图片对齐/检索偏移）
            if _PUBNO_PATTERN.search(text):
                continue
            if "申请日" not in text or "摘要" not in text:
                continue
            if "链接到 incoPat" in text or "incoPat" in text or "incopat" in text:
                continue

            lines = text.splitlines()
            title_idx = next((i for i, l in enumerate(lines) if l.strip()), None)
            if title_idx is None:
                continue
            title_line = lines[title_idx].strip()
            title = re.sub(r"^\s*\d{1,3}[、.．]\s*", "", title_line).strip()
            pubno = _best_pubno_for_title(title)
            if not pubno:
                continue
            lines.insert(title_idx + 1, f"链接到 incoPat：到 incoPat 中查看 {pubno}")
            _set_text(ck, "\n".join(lines))

    def _is_entry_text_chunk(ck: dict) -> bool:
        if not _is_text_chunk(ck):
            return False
        text = _get_text(ck)
        if not text or not isinstance(text, str):
            return False
        if "申请日" not in text or "摘要" not in text:
            return False
        lines = [l.strip() for l in text.splitlines() if l.strip()]
        if not lines:
            return False
        return _is_title_line(lines[0])

    entry_list = sorted([( _pos_key(ck), ck) for ck in chunks if _is_entry_text_chunk(ck)], key=lambda x: x[0])
    entry_pos = [p for p, _ in entry_list]
    min_entry_page = min((p[0] for p, _ in entry_list), default=10**9)

    for ck in chunks:
        if not _is_image_chunk(ck):
            continue

        if not entry_list:
            continue
        pos = _pos_key(ck)
        if pos[0] < min_entry_page:
            # 封面/前言页图片：不要强行绑定到条目
            continue

        idx = bisect_right(entry_pos, pos) - 1
        if idx < 0:
            continue
        entry = entry_list[idx][1] if idx >= 0 else entry_list[0][1]
        entry_text = _get_text(entry)
        if not entry_text:
            continue
        _set_text(ck, entry_text)

    return chunks


def chunk(filename, binary=None, from_page=0, to_page=100000, lang="Chinese", callback=None, **kwargs):
    """
    Outlined：按“标题/条目”结构分片（适用于报告类 PDF），并保留表格/图片为独立 chunk。
    """
    from rag.app import naive

    if not str(filename).lower().endswith(".pdf"):
        return naive.chunk(
            filename,
            binary=binary,
            from_page=from_page,
            to_page=to_page,
            lang=lang,
            callback=callback,
            **kwargs,
        )

    if callback is None:

        def callback(prog=None, msg=""):
            return None

    is_english = lang.lower() == "english"
    parser_config = kwargs.get(
        "parser_config",
        {
            "chunk_token_num": 512,
            "delimiter": "\n!?。；！？",
            "layout_recognize": "DeepDOC",
            "table_context_size": 256,
            "image_context_size": 256,
        },
    )

    table_context_size = max(0, int(parser_config.get("table_context_size", 0) or 0))
    image_context_size = max(0, int(parser_config.get("image_context_size", 0) or 0))

    doc = {
        "docnm_kwd": filename,
        "title_tks": rag_tokenizer.tokenize(Path(filename).stem),
    }
    doc["title_sm_tks"] = rag_tokenizer.fine_grained_tokenize(doc["title_tks"])

    layout_recognizer, parser_model_name = normalize_layout_recognizer(parser_config.get("layout_recognize", "DeepDOC"))
    if isinstance(layout_recognizer, bool):
        layout_recognizer = "DeepDOC" if layout_recognizer else "Plain Text"

    name = (layout_recognizer or "").strip().lower()
    parser = naive.PARSERS.get(name, naive.by_plaintext)

    callback(0.1, "Start to parse.")
    sections, tables, pdf_parser = parser(
        filename=filename,
        binary=binary,
        from_page=from_page,
        to_page=to_page,
        lang=lang,
        callback=callback,
        layout_recognizer=layout_recognizer,
        mineru_llm_name=parser_model_name,
        **kwargs,
    )

    if not sections and not tables:
        return []

    callback(0.8, "Finish parsing.")

    res = tokenize_table(tables, doc, is_english)

    section_items: list[_Section] = []
    for idx, sec in enumerate(sections or []):
        txt, pos = _split_section(sec)
        if not isinstance(txt, str):
            continue
        txt = txt.strip()
        if not txt:
            continue
        pos = pos.strip() if isinstance(pos, str) else ""

        full = (txt + "\n" + pos) if pos else txt
        page, left, right, top, bottom = _extract_line_tag(full)
        clean_txt = _strip_line_tags(txt).strip()

        section_items.append(
            _Section(
                text=txt,
                pos=pos,
                clean_text=clean_txt,
                page=page,
                left=left,
                right=right,
                top=top,
                bottom=bottom,
                idx=idx,
            )
        )

    if section_items:
        section_items.sort(
            key=lambda it: (
                it.page if it.page is not None else 10**9,
                it.top if it.top is not None else 10**9,
                it.left if it.left is not None else 10**9,
                it.idx,
            )
        )

    chunk_groups: list[list[_Section]] = []
    cur: list[_Section] = []
    cur_has_title = False
    cur_page: int | None = None

    def _flush_group():
        nonlocal cur, cur_has_title, cur_page
        if cur:
            chunk_groups.append(cur)
        cur = []
        cur_has_title = False
        cur_page = None

    for it in section_items:
        is_title = _is_title_line(it.clean_text)

        if cur and not cur_has_title and cur_page is not None and it.page is not None and it.page != cur_page:
            _flush_group()

        if is_title and cur:
            _flush_group()

        cur.append(it)
        if is_title:
            cur_has_title = True
        if it.page is not None and cur_page is None:
            cur_page = it.page

    _flush_group()

    processed_groups: list[list[_Section]] = []
    for grp in chunk_groups:
        if not grp:
            continue
        if any(_is_title_line(it.clean_text) for it in grp):
            processed_groups.append(grp)
        else:
            processed_groups.extend(_split_preface_by_gaps(grp))

    chunk_texts: list[str] = []
    page_images = getattr(pdf_parser, "page_images", None) if pdf_parser else None

    def _page_height(page: int) -> float | None:
        if not page_images or not isinstance(page_images, list):
            return None
        if not (1 <= page <= len(page_images)):
            return None
        try:
            return float(page_images[page - 1].size[1])
        except Exception:
            return None

    def _format_tag(page: int, left: float, right: float, top: float, bottom: float) -> str:
        return f"@@{page}\t{left:.1f}\t{right:.1f}\t{top:.1f}\t{bottom:.1f}##"

    for idx, grp in enumerate(processed_groups):
        if not grp:
            continue
        parts = ["\n" + it.text for it in grp if isinstance(it.text, str) and it.text.strip()]
        if not parts:
            continue

        content = "".join(parts)

        # 坐标范围修正：MinerU 有时会给“长段落”只返回首行 bbox，导致 positions 仅覆盖首尾行。
        # 这里按“分组边界（下一个标题/下一个块的 top）”扩展每个 chunk 的 bbox，保证预览/高亮覆盖整段内容。
        group_tags: list[str] = []
        per_page: dict[int, dict[str, list[float]]] = {}
        for it in grp:
            if it.page is None:
                continue
            buf = per_page.setdefault(it.page, {"left": [], "right": [], "top": [], "bottom": []})
            if it.left is not None:
                buf["left"].append(float(it.left))
            if it.right is not None:
                buf["right"].append(float(it.right))
            if it.top is not None:
                buf["top"].append(float(it.top))
            if it.bottom is not None:
                buf["bottom"].append(float(it.bottom))

        if per_page:
            pages = sorted(per_page.keys())
            next_first = processed_groups[idx + 1][0] if idx + 1 < len(processed_groups) and processed_groups[idx + 1] else None
            next_page = next_first.page if next_first else None
            next_top = next_first.top if next_first else None

            for p in pages:
                info = per_page[p]
                if not info["top"]:
                    continue
                ph = _page_height(p)
                top = min(info["top"])
                # chunk 跨页时，中间/末页通常从页顶继续排版，但 MinerU 可能只给出部分 bbox（如首尾行）。
                # 对非首页的段落，把 top 扩展到页顶，避免高亮/预览只覆盖“收尾几行”。
                if ph is not None and p != pages[0]:
                    top = 0.0
                left = min(info["left"]) if info["left"] else 0.0
                right = max(info["right"]) if info["right"] else left + 300.0
                bottom = max(info["bottom"]) if info["bottom"] else (top + 2.0)
                if p != pages[-1]:
                    if ph is not None:
                        bottom = ph
                else:
                    if next_page == p and next_top is not None:
                        bottom = float(next_top) - 2.0
                        if ph is not None:
                            bottom = min(bottom, ph)
                        bottom = max(bottom, top + 2.0)
                    elif ph is not None:
                        bottom = ph

                if ph is not None:
                    bottom = min(bottom, ph)
                if bottom <= top:
                    bottom = top + 2.0
                group_tags.append(_format_tag(p, left, right, top, bottom))

        if not group_tags:
            # 兜底：没有足够位置信息时，仍使用原始的逐行 tag
            group_tags = [it.pos for it in grp if it.pos]

        chunk_texts.append(content + "".join(group_tags))

    if chunk_texts:
        res.extend(tokenize_chunks(chunk_texts, doc, is_english, pdf_parser))

    _normalize_outlined_chunks(res, eng=is_english)

    return res
