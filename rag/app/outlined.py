import base64
import json
import os

import requests


def _service_base_url() -> str:
    base = (
        os.environ.get("RAGFLOW_OUTLINED_API_BASE_URL")
        or os.environ.get("OUTLINED_API_BASE_URL")
        or "http://127.0.0.1:9888"
    )
    return base.rstrip("/")


def _service_timeout_seconds() -> float:
    try:
        return float(os.environ.get("RAGFLOW_OUTLINED_API_TIMEOUT_S", "1800"))
    except Exception:
        return 1800.0


def chunk(
    filename,
    binary=None,
    from_page=0,
    to_page=100000,
    lang="Chinese",
    callback=None,
    **kwargs,
):
    if not binary:
        raise ValueError("Outlined 需要传入 binary")

    if callback is None:

        def callback(prog=None, msg=""):
            return None

    parser_config = kwargs.get("parser_config") or {}
    parse_method = kwargs.get("parse_method") or "raw"

    payload = {
        "filename": filename,
        "lang": lang,
        "from_page": from_page,
        "to_page": to_page,
        "parser_config": parser_config,
        "parse_method": parse_method,
    }

    url = f"{_service_base_url()}/v1/outlined/chunk"
    timeout = _service_timeout_seconds()

    callback(0.1, f"Outlined：调用外部服务分片（{url}）")
    resp = requests.post(
        url,
        files={"file": (os.path.basename(filename), binary, "application/pdf")},
        data={"payload": json.dumps(payload, ensure_ascii=False)},
        timeout=timeout,
    )
    resp.raise_for_status()
    obj = resp.json()

    if int(obj.get("code") or 0) != 0:
        raise RuntimeError(obj.get("message") or "Outlined 服务返回错误")

    data = obj.get("data") or {}
    chunks = data.get("chunks") or []
    if not isinstance(chunks, list):
        raise RuntimeError("Outlined 服务返回 chunks 非列表")

    for ck in chunks:
        if not isinstance(ck, dict):
            continue
        image_b64 = ck.pop("image_b64", None)
        if isinstance(image_b64, str) and image_b64.strip():
            try:
                ck["image"] = base64.b64decode(image_b64)
            except Exception:
                ck["image"] = b""
    callback(0.95, "Outlined：外部服务分片完成")
    return chunks
