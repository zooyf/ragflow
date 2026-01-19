def test_bbox_短文本不应扩展():
    from rag.app import outlined

    left, right = outlined._maybe_expand_horizontal_bbox(
        left=51.0,
        right=287.0,
        page=5,
        clean_len=199,
        page_width=595.0,
        page_ref_lr={5: (51.0, 544.0)},
    )
    assert (left, right) == (51.0, 287.0)


def test_bbox_短文本多行且过窄时仍应扩展():
    from rag.app import outlined

    left, right = outlined._maybe_expand_horizontal_bbox(
        left=51.0,
        right=200.0,
        page=5,
        clean_len=199,
        line_count=2,
        page_width=None,
        page_ref_lr={5: (51.0, 544.0)},
    )
    assert (left, right) == (51.0, 544.0)


def test_bbox_长文本应按页宽兜底扩展():
    from rag.app import outlined

    left, right = outlined._maybe_expand_horizontal_bbox(
        left=51.0,
        right=287.0,
        page=5,
        clean_len=500,
        page_width=595.0,
        page_ref_lr={},
    )
    assert left <= 51.0
    assert right >= 0.92 * 595.0 - 1e-6


def test_bbox_无页宽时应按同页参考扩展():
    from rag.app import outlined

    left, right = outlined._maybe_expand_horizontal_bbox(
        left=51.0,
        right=287.0,
        page=5,
        clean_len=500,
        page_width=None,
        page_ref_lr={5: (51.0, 544.0)},
    )
    assert (left, right) == (51.0, 544.0)


def test_bbox_已足够宽时不应扩展():
    from rag.app import outlined

    left, right = outlined._maybe_expand_horizontal_bbox(
        left=47.0,
        right=547.0,
        page=5,
        clean_len=500,
        page_width=595.0,
        page_ref_lr={5: (51.0, 544.0)},
    )
    assert (left, right) == (47.0, 547.0)
