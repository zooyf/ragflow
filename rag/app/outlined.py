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
from dataclasses import dataclass
from pathlib import Path
from statistics import median

from common.parser_config_utils import normalize_layout_recognizer
from rag.app import naive
from rag.nlp import attach_media_context, rag_tokenizer, tokenize_chunks, tokenize_table


_TITLE_PATTERNS = [
    re.compile(r"^\s*\d{1,3}[、.．]\s*\S"),
    re.compile(r"^\s*[一二三四五六七八九十百]+[、.．]\s*\S"),
    re.compile(r"^\s*第[一二三四五六七八九十百0-9]+[章节条]\S*"),
]

_LINE_TAG_PATTERN = re.compile(r"@@(?P<pn>[0-9-]+)\t(?P<x0>[0-9.]+)\t(?P<x1>[0-9.]+)\t(?P<top>[0-9.]+)\t(?P<bottom>[0-9.]+)##")
_LINE_TAG_STRIPPER = re.compile(r"@@[0-9-]+\t[0-9.\t]+##")


@dataclass(frozen=True)
class _Section:
    text: str
    pos: str
    clean_text: str
    page: int | None
    left: float | None
    top: float | None
    bottom: float | None
    idx: int


def _strip_line_tags(text: str) -> str:
    return _LINE_TAG_STRIPPER.sub("", text or "")


def _extract_line_tag(text: str) -> tuple[int | None, float | None, float | None, float | None]:
    if not text:
        return None, None, None, None
    match = _LINE_TAG_PATTERN.search(text)
    if not match:
        return None, None, None, None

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
        top = float(match.group("top"))
    except Exception:
        top = None
    try:
        bottom = float(match.group("bottom"))
    except Exception:
        bottom = None
    return page, left, top, bottom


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


def chunk(filename, binary=None, from_page=0, to_page=100000, lang="Chinese", callback=None, **kwargs):
    """
    Outlined：按“标题/条目”结构分片（适用于报告类 PDF），并保留表格/图片为独立 chunk。
    """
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
        page, left, top, bottom = _extract_line_tag(full)
        clean_txt = _strip_line_tags(txt).strip()

        section_items.append(
            _Section(
                text=txt,
                pos=pos,
                clean_text=clean_txt,
                page=page,
                left=left,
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
    for grp in processed_groups:
        parts: list[str] = []
        for it in grp:
            piece = "\n" + it.text
            if it.pos and it.pos not in piece:
                piece += it.pos
            parts.append(piece)
        if parts:
            chunk_texts.append("".join(parts))

    if chunk_texts:
        res.extend(tokenize_chunks(chunk_texts, doc, is_english, pdf_parser))

    if table_context_size or image_context_size:
        attach_media_context(res, table_context_size, image_context_size)

    return res
