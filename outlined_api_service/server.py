import base64
import json
import os
from io import BytesIO
from typing import Any

from flask import Flask, jsonify, request
from PIL import Image

from outlined_api_service.outlined_chunker import chunk as outlined_chunk


app = Flask(__name__)


def _encode_image_to_jpeg_bytes(img: Any) -> bytes | None:
    if img is None:
        return None
    if isinstance(img, (bytes, bytearray)):
        return bytes(img)
    if isinstance(img, Image.Image):
        with BytesIO() as buf:
            out = img
            if out.mode in ("RGBA", "P"):
                out = out.convert("RGB")
            out.save(buf, format="JPEG")
            return buf.getvalue()
    return None


def _jsonable_value(val: Any):
    try:
        import numpy as np

        if isinstance(val, np.generic):
            return val.item()
    except Exception:
        pass

    if isinstance(val, (set, tuple)):
        return list(val)
    return val


def _serialize_chunks(chunks: list[dict[str, Any]]) -> list[dict[str, Any]]:
    out: list[dict[str, Any]] = []
    for ck in chunks:
        item: dict[str, Any] = {}
        for k, v in ck.items():
            if k == "image":
                jpeg = _encode_image_to_jpeg_bytes(v)
                if jpeg:
                    item["image_b64"] = base64.b64encode(jpeg).decode("utf-8")
                continue
            item[k] = _jsonable_value(v)
        out.append(item)
    return out


@app.get("/health")
def health():
    return jsonify({"ok": True})


@app.post("/v1/outlined/chunk")
def chunk_api():
    if not os.environ.get("MINERU_APISERVER"):
        return jsonify({"code": 1, "message": "缺少环境变量：MINERU_APISERVER"}), 400

    file = request.files.get("file")
    if not file:
        return jsonify({"code": 1, "message": "缺少上传文件：file"}), 400

    payload_raw = request.form.get("payload") or ""
    payload = {}
    if payload_raw:
        try:
            payload = json.loads(payload_raw)
        except Exception as e:
            return jsonify({"code": 1, "message": f"payload 不是合法 JSON：{e}"}), 400

    filename = payload.get("filename") or file.filename or "document.pdf"
    lang = payload.get("lang") or "Chinese"
    from_page = int(payload.get("from_page") or 0)
    to_page = int(payload.get("to_page") or 100000)
    parser_config = payload.get("parser_config") or {}
    parse_method = payload.get("parse_method") or "raw"

    try:
        binary = file.read()
        chunks = outlined_chunk(
            filename,
            binary=binary,
            from_page=from_page,
            to_page=to_page,
            lang=lang,
            callback=None,
            parser_config=parser_config,
            parse_method=parse_method,
        )
        return jsonify({"code": 0, "data": {"chunks": _serialize_chunks(chunks)}})
    except Exception as e:
        return jsonify({"code": 1, "message": str(e)}), 500


def main():
    port = int(os.environ.get("OUTLINED_API_PORT", "9888"))
    host = os.environ.get("OUTLINED_API_HOST", "0.0.0.0")
    app.run(host=host, port=port, debug=False, use_reloader=False)


if __name__ == "__main__":
    main()

