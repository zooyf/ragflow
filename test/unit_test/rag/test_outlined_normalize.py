import re


def _mk_chunk(
    *,
    doc_type: str | None,
    content: str,
    page: int,
    top: int,
    left: int = 50,
    right: int | None = None,
    bottom: int | None = None,
):
    if right is None:
        right = left + 100
    if bottom is None:
        bottom = top + 10
    chunk: dict = {
        "content_with_weight": content,
        "page_num_int": [page],
        "top_int": [top],
        "position_int": [(page, left, right, top, bottom)],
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


def test_normalize_目录表不应在表格后重复标题():
    from rag.app import outlined

    chunks = [
        _mk_chunk(
            doc_type="table",
            content=(
                "1、方法类\n<table><tr><td>类型</td><td>公开号</td><td>标题</td></tr>"
                "<tr><td>方法类（1件）</td><td>CN1</td><td>一种混匀装置</td></tr>"
                "</table>\n1、方法类"
            ),
            page=2,
            top=80,
        )
    ]

    outlined._normalize_outlined_chunks(chunks)

    assert len(chunks) == 1
    text = chunks[0]["content_with_weight"].strip()
    assert text.startswith("1、方法类\n<table>")
    assert text.endswith("</table>"), text
    assert text.count("1、方法类") == 1, text


def test_normalize_IMAGE占位图也应对齐到最近条目_但封面不对齐():
    from rag.app import outlined

    cover = _mk_chunk(doc_type="image", content="IMAGE", page=1, top=100)
    entry = _mk_chunk(
        doc_type=None,
        content="8、一种混匀装置\n申请日：2024-04-03\n摘要 (中文)：xxx\n摘要附图：",
        page=10,
        top=100,
    )
    img = _mk_chunk(doc_type="image", content="IMAGE", page=10, top=300, left=100)
    chunks = [cover, entry, img]

    outlined._normalize_outlined_chunks(chunks)

    assert chunks[0].get("doc_type_kwd") == "image"
    assert chunks[0]["content_with_weight"] == "IMAGE"
    assert chunks[2].get("doc_type_kwd") == "image"
    assert chunks[2]["content_with_weight"] == entry["content_with_weight"]


def test_normalize_图片块在条目文本之前也应对齐到最近条目():
    from rag.app import outlined

    entry_prev = _mk_chunk(
        doc_type=None,
        content="1、上一条标题\n链接到 incoPat：到 incoPat 中查看 CN900000000B申请日：2021-01-01\n摘要 (中文)：xxx\n摘要附图：",
        page=7,
        top=600,
    )
    img = _mk_chunk(doc_type="image", content="IMAGE", page=8, top=100, left=100)
    entry_next = _mk_chunk(
        doc_type=None,
        content="2、下一条标题\n链接到 incoPat：到 incoPat 中查看 CN900000001B申请日：2021-01-02\n摘要 (中文)：yyy\n摘要附图：",
        page=8,
        top=300,
    )
    chunks = [entry_prev, img, entry_next]

    outlined._normalize_outlined_chunks(chunks)

    assert chunks[1].get("doc_type_kwd") == "image"
    assert chunks[1]["content_with_weight"] == entry_next["content_with_weight"]


def test_normalize_图片块落在上一条目范围内应优先绑定上一条目():
    from rag.app import outlined

    entry_prev = _mk_chunk(
        doc_type=None,
        content="1、上一条标题\n链接到 incoPat：到 incoPat 中查看 CN900000000B申请日：2021-01-01\n摘要 (中文)：xxx\n摘要附图：",
        page=5,
        top=300,
        bottom=800,
    )
    img = _mk_chunk(doc_type="image", content="IMAGE", page=5, top=594, bottom=726, left=107, right=318)
    entry_next = _mk_chunk(
        doc_type=None,
        content="2、下一条标题\n链接到 incoPat：到 incoPat 中查看 CN900000001B申请日：2021-01-02\n摘要 (中文)：yyy\n摘要附图：",
        page=5,
        top=780,
        bottom=900,
    )
    chunks = [entry_prev, img, entry_next]

    outlined._normalize_outlined_chunks(chunks)

    assert chunks[1].get("doc_type_kwd") == "image"
    assert chunks[1]["content_with_weight"] == entry_prev["content_with_weight"]


def test_normalize_条目缺少公开号时可从目录表补齐():
    from rag.app import outlined

    catalog = _mk_chunk(
        doc_type="table",
        content=(
            "3、仪器耗材类\n<table><tr><td>类型</td><td>公开号</td><td>标题</td></tr>"
            "<tr><td>仪器耗材类（1件）</td><td>CN222816741U</td><td>一种混匀装置</td></tr>"
            "</table>"
        ),
        page=8,
        top=80,
    )
    entry = _mk_chunk(
        doc_type=None,
        content="8、一种混匀装置\n申请日：2024-04-03\n摘要 (中文)：xxx",
        page=9,
        top=100,
    )
    chunks = [catalog, entry]

    outlined._normalize_outlined_chunks(chunks)

    assert "CN222816741U" in chunks[1]["content_with_weight"]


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
