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

from common.token_utils import num_tokens_from_string
from common.parser_config_utils import normalize_layout_recognizer
from rag.app import naive
from rag.nlp import rag_tokenizer, tokenize_chunks, tokenize_table, attach_media_context


_TITLE_PATTERNS = [
    re.compile(r"^\\s*\\d{1,3}[、.．]\\s*\\S"),
    re.compile(r"^\\s*[一二三四五六七八九十百]+[、.．]\\s*\\S"),
    re.compile(r"^\\s*第[一二三四五六七八九十百0-9]+[章节条]\\S*"),
]


def _is_title_line(text: str) -> bool:
    if not text:
        return False
    t = text.strip()
    if not t:
        return False
    if len(t) > 80:
        return False
    return any(p.search(t) for p in _TITLE_PATTERNS)


def chunk(filename, binary=None, from_page=0, to_page=100000, lang="Chinese", callback=None, **kwargs):
    """
    Outlined：按“标题/条目”结构分片（适用于报告类 PDF），并保留表格/图片为独立 chunk。
    """
    if not re.search(r"\\.pdf$", filename, re.IGNORECASE):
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
    chunk_token_num = max(0, int(parser_config.get("chunk_token_num", 512) or 0))

    doc = {
        "docnm_kwd": filename,
        "title_tks": rag_tokenizer.tokenize(re.sub(r"\\.[a-zA-Z]+$", "", filename)),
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

    normalized_sections: list[tuple[str, str]] = []
    for sec in sections or []:
        if isinstance(sec, str):
            txt = sec
            pos = ""
        elif isinstance(sec, tuple) and len(sec) >= 2:
            txt = sec[0]
            pos = sec[-1] if isinstance(sec[-1], str) else ""
        else:
            continue

        if not isinstance(txt, str):
            continue
        txt = txt.strip()
        if not txt:
            continue
        pos = pos.strip() if isinstance(pos, str) else ""
        normalized_sections.append((txt, pos))

    chunks: list[str] = []
    buf: list[str] = []
    buf_tokens = 0
    current_title: tuple[str, str] | None = None

    def _flush():
        nonlocal buf, buf_tokens
        if buf:
            chunks.append("".join(buf))
        buf = []
        buf_tokens = 0

    for txt, pos in normalized_sections:
        title_hit = _is_title_line(txt)
        if title_hit:
            _flush()
            current_title = (txt, pos)

        sec_tokens = max(0, num_tokens_from_string(txt))
        if chunk_token_num > 0 and buf and buf_tokens + sec_tokens > chunk_token_num:
            _flush()
            if current_title and not title_hit:
                t_txt, t_pos = current_title
                t_piece = "\n" + t_txt
                if t_pos and t_pos not in t_piece:
                    t_piece += t_pos
                buf.append(t_piece)
                buf_tokens += max(0, num_tokens_from_string(t_txt))

        piece = "\n" + txt
        if pos and pos not in piece:
            piece += pos
        buf.append(piece)
        buf_tokens += sec_tokens

    _flush()

    if chunks:
        res.extend(tokenize_chunks(chunks, doc, is_english, pdf_parser))

    if table_context_size or image_context_size:
        attach_media_context(res, table_context_size, image_context_size)

    return res
