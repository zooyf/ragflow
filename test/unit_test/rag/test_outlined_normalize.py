import re


def _mk_chunk(*, doc_type: str | None, content: str, page: int, top: int, left: int = 50):
    chunk: dict = {
        "content_with_weight": content,
        "page_num_int": [page],
        "top_int": [top],
        "position_int": [(page, left, left + 100, top, top + 10)],
    }
    if doc_type:
        chunk["doc_type_kwd"] = doc_type
    return chunk


def test_normalize_方法类目录表_应仅保留标题与表格():
    from rag.app import outlined

    table_html = (
        "<table><tr><td>类型</td><td>公开号</td><td>标题</td></tr>"
        "<tr><td>方法类（4件）</td><td>CN118497321B</td><td>一种基于核酸恒温扩增...</td></tr>"
        "</table>"
    )
    noisy_prefix = "1、一种基于核酸恒温扩增的核酸绝对定量系统和核酸绝对定量方法\n链接到 incoPat：到 incoPat 中查看 CN118497321B申请日：2024-05-31\n"
    chunks = [
        _mk_chunk(doc_type="table", content=noisy_prefix + table_html, page=2, top=90),
        _mk_chunk(doc_type=None, content="1、一种基于核酸恒温扩增的核酸绝对定量系统和核酸绝对定量方法\n摘要 (中文)：...", page=2, top=220),
    ]

    outlined._normalize_outlined_chunks(chunks)

    assert len(chunks) == 2
    assert chunks[0].get("doc_type_kwd") == "table"
    text = chunks[0]["content_with_weight"]
    assert text.startswith("1、方法类\n<table>"), text
    assert "链接到 incoPat" not in text
    assert "申请日" not in text
    assert "摘要 (中文)" not in text


def test_normalize_分类标题应并入紧随其后的目录表():
    from rag.app import outlined

    heading = _mk_chunk(doc_type=None, content="2、试剂类", page=4, top=70)
    table = _mk_chunk(
        doc_type="table",
        content="<table><tr><td>类型</td><td>公开号</td><td>标题</td></tr><tr><td>试剂类（1件）</td><td>CN1</td><td>xxx</td></tr></table>",
        page=4,
        top=90,
    )
    chunks = [heading, table]

    outlined._normalize_outlined_chunks(chunks)

    assert len(chunks) == 1
    assert chunks[0].get("doc_type_kwd") == "table"
    assert chunks[0]["content_with_weight"].startswith("2、试剂类\n<table>")


def test_normalize_应删除无法解析且无图的伪表格块():
    from rag.app import outlined

    failed = _mk_chunk(
        doc_type="table",
        content="FAILED TO PARSE TABLE\n本段其实是正文，不应作为表格。",
        page=5,
        top=70,
    )
    chunks = [failed]
    outlined._normalize_outlined_chunks(chunks)
    assert chunks == []


def test_normalize_图片块文本应与所属条目一致且不重复():
    from rag.app import outlined

    entry9 = _mk_chunk(
        doc_type=None,
        content="9、条目九标题\n链接到 incoPat：到 incoPat 中查看 CN900000001B申请日：2021-01-01\n摘要 (中文)：条目九摘要。\n摘要附图：",
        page=10,
        top=100,
    )
    entry10 = _mk_chunk(
        doc_type=None,
        content="10、条目十标题\n链接到 incoPat：到 incoPat 中查看 CN900000002B申请日：2021-01-02\n摘要 (中文)：条目十摘要。\n摘要附图：",
        page=10,
        top=400,
    )
    image = _mk_chunk(
        doc_type="image",
        content=(
            "10、条目十标题\n链接到 incoPat：到 incoPat 中查看 CN900000002B申请日：2021-01-02\n"
            "10、条目十标题\n链接到 incoPat：到 incoPat 中查看 CN900000002B申请日：2021-01-02\n"
        ),
        page=10,
        top=250,
        left=100,
    )
    chunks = [entry9, image, entry10]

    outlined._normalize_outlined_chunks(chunks)

    assert chunks[1].get("doc_type_kwd") == "image"
    assert chunks[1]["content_with_weight"] == entry9["content_with_weight"]
    assert chunks[1]["content_with_weight"].count("链接到 incoPat") == 1
    pubs = set(re.findall(r"CN\d{6,}[A-Z0-9]*", chunks[1]["content_with_weight"]))
    assert pubs == {"CN900000001B"}
