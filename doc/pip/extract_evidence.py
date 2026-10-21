#!/usr/bin/env python3
"""Read this capture offline and print only allowlisted PiP evidence.

No requests are replayed. No account/device IDs, credentials, or signed URLs
are emitted. Protobuf field numbers come from the repository's pbjson.dart
files; the playerunite envelope is matched structurally, not a complete schema.
"""

import base64
import collections
import gzip
import hashlib
import json
from pathlib import Path
import re
import struct
import sys
from urllib.parse import urlsplit


def body(part):
    text = part.get("text", "")
    return base64.b64decode(text) if part.get("encoding") == "base64" else text.encode()


def varint(data, pos=0):
    value = 0
    for shift in range(0, 70, 7):
        byte = data[pos]
        pos += 1
        value |= (byte & 127) << shift
        if byte < 128:
            return value, pos
    raise ValueError("invalid varint")


def fields(data):
    result = collections.defaultdict(list)
    pos = 0
    while pos < len(data):
        tag, pos = varint(data, pos)
        number, wire = tag >> 3, tag & 7
        if number == 0:
            raise ValueError("invalid field number")
        if wire == 0:
            value, pos = varint(data, pos)
        else:
            if wire == 2:
                size, pos = varint(data, pos)
            elif wire in (1, 5):
                size = 8 if wire == 1 else 4
            else:
                raise ValueError("unsupported wire type")
            value = data[pos:pos + size]
            pos += size
            if len(value) != size:
                raise ValueError("truncated protobuf")
        result[number].append(value)
    return dict(result)


def first(message, number, default=None):
    return message.get(number, [default])[0]


def child(message, number):
    return fields(first(message, number, b""))


def grpc(part, headers):
    data, result = body(part), []
    encoding = next((h["value"] for h in headers if h["name"].lower() == "grpc-encoding"), "identity")
    while data:
        if len(data) < 5:
            raise ValueError("truncated gRPC header")
        flag, size = data[0], int.from_bytes(data[1:5], "big")
        payload, data = data[5:5 + size], data[5 + size:]
        if len(payload) != size or flag not in (0, 1):
            raise ValueError("invalid gRPC frame")
        if flag:
            if encoding != "gzip":
                raise ValueError("unsupported gRPC compression")
            payload = gzip.decompress(payload)
        result.append(fields(payload))
    return result


def config_map(message):
    return {first(fields(item), 1): child(fields(item), 2) for item in message.get(1, [])}


def telemetry(data):
    # RDIO is a capture-observed record boundary. This is a targeted extractor,
    # not a full decoder for the proprietary log container.
    allowed = {
        "inside_auto_miniplayer", "auto_pip", "miniplayer_size", "type",
        "is_auto_access", "event", "player", "rate", "time", "auto", "biz",
    }
    for record in data.split(b"RDIO")[1:]:
        match = re.search(rb"\x07eventId(.{4})", record, re.S)
        if not match:
            continue
        length = int.from_bytes(match[1], "big") & 0x7fffffff
        name = record[match.end():match.end() + length].decode("utf-8")
        if not re.fullmatch(r"(?:main\.player\.pip|player\.(?:pip|miniplayer)\.[a-z0-9_.-]+|player\.parameters\.state\.sys)", name):
            continue
        values = {}
        for pos, byte in enumerate(record):
            if byte != 0x6a:  # field 13, length-delimited key/value entry
                continue
            try:
                size, start = varint(record, pos + 1)
                pair = fields(record[start:start + size])
                if set(pair) != {1, 2} or len(pair[1]) != 1 or len(pair[2]) != 1:
                    continue
                key = first(pair, 1).decode("utf-8")
                if key in allowed:
                    values[key] = first(pair, 2).decode("utf-8")
            except (ValueError, IndexError, UnicodeDecodeError, AttributeError):
                continue
        yield {"event": name, "parameters": values}


def mp4_init(data):
    result = {"boxes": []}

    def walk(lo, hi, top=False):
        pos = lo
        while pos + 8 <= hi:
            size, tag = struct.unpack_from(">I4s", data, pos)
            if size < 8:
                break
            if top:
                result["boxes"].append({"type": tag.decode("ascii"), "offset": pos, "size": size, "complete": pos + size <= hi})
            if pos + size > hi:
                break  # captured Range may end inside the first mdat
            if tag in (b"moov", b"trak", b"mdia", b"minf", b"stbl"):
                walk(pos + 8, pos + size)
            elif tag == b"stsd":
                entry = pos + 16
                codec = data[entry + 4:entry + 8].decode("ascii")
                result["sample_entry"] = codec
                if codec in ("av01", "avc1", "hvc1", "hev1"):
                    result["dimensions"] = struct.unpack_from(">HH", data, entry + 32)
                elif codec == "mp4a":
                    result["channels"] = struct.unpack_from(">H", data, entry + 24)[0]
                    result["sample_rate"] = struct.unpack_from(">I", data, entry + 32)[0] >> 16
            elif tag == b"sidx":
                version = data[pos + 8]
                scale = struct.unpack_from(">I", data, pos + 16)[0]
                cursor = pos + 20 + (16 if version else 8) + 2
                count = struct.unpack_from(">H", data, cursor)[0]
                cursor += 2
                refs = []
                for _ in range(min(count, 3)):
                    size_bits, duration, sap = struct.unpack_from(">III", data, cursor)
                    cursor += 12
                    refs.append({"size": size_bits & 0x7fffffff, "duration_seconds": duration / scale, "starts_with_SAP": bool(sap >> 31)})
                result["sidx"] = {"timescale": scale, "reference_count": count, "first_references": refs}
            pos += size

    walk(0, len(data), True)
    return result


def main(path):
    raw = path.read_bytes()
    log = json.loads(raw)["log"]
    entries = log["entries"]
    output = {
        "source_sha256": hashlib.sha256(raw).hexdigest(),
        "entries": len(entries),
        "first_request": entries[0]["startedDateTime"],
        "last_request": entries[-1]["startedDateTime"],
        "grpc": [], "telemetry_uploads": [], "media_init": [],
    }
    for index, entry in enumerate(entries, 1):
        request, response = entry["request"], entry["response"]
        url = urlsplit(request["url"])
        item = {"entry": index, "request_time": entry["startedDateTime"]}
        content = response["content"]
        if (content.get("mimeType") or "").startswith("application/grpc"):
            method = url.path.rsplit("/", 1)[-1]
            if method not in ("PlayConf", "PlayViewUnite", "PlayHalfChannels"):
                continue
            item.update(host=url.hostname, method=method, grpc_status=next((h["value"] for h in response["headers"] if h["name"].lower() == "grpc-status"), None))
            replies = grpc(content, response["headers"])
            if replies:
                reply = replies[0]
                if method == "PlayConf":
                    config = child(reply, 1)
                    item["small_window"] = {"show": first(child(config, 23), 1, 0), "conf_type": first(child(config, 23), 2), "field_value_switch": first(child(child(config, 23), 3), 1), "conf_value_present": 4 in child(config, 23)}
                elif method == "PlayViewUnite":
                    req = grpc(request["postData"], request["headers"])[0]
                    vodreq, vod = child(req, 1), child(reply, 1)
                    item["vod_request"] = {"qn": first(vodreq, 3), "fnval": first(vodreq, 5), "qn_policy": first(vodreq, 12), "unknown_field_14": first(vodreq, 14)}
                    item["vod_response"] = {"quality": first(vod, 1), "format": first(vod, 2).decode(), "duration_ms": first(vod, 3), "top_level_video_codecid": first(vod, 4)}
                    arc, device = config_map(child(reply, 2)), config_map(child(reply, 3))
                    item["features"] = {}
                    for key in (9, 23):
                        a, d = arc[key], child(device[key], 1)
                        packed = b"".join(a.get(4, []))
                        scenes, pos = [], 0
                        while pos < len(packed):
                            value, pos = varint(packed, pos)
                            scenes.append(value)
                        item["features"][str(key)] = {"is_support": bool(first(a, 1, 0)), "disabled": bool(first(a, 2, 0)), "unsupport_scene": scenes, "switch_val_present": 1 in d, "switch_val": first(d, 1)}
                elif method == "PlayHalfChannels":
                    menus = []
                    for group in reply.get(1, []):
                        for raw_item in fields(group).get(2, []):
                            menu = fields(raw_item)
                            base = child(menu, 1)
                            if first(base, 3) in (4, 9):
                                params = {first(fields(p), 1).decode(): first(fields(p), 2).decode() for p in base.get(5, [])}
                                menus.append({"title": first(base, 2).decode(), "setting_item_type": first(base, 3), "option": params.get("option")})
                    item["menus"] = menus
            output["grpc"].append(item)
        elif url.hostname == "dataflow.biliapi.com":
            post = request.get("postData", {})
            if post.get("text"):
                events = list(telemetry(gzip.decompress(body(post))))
                if events:
                    item["events"] = events
                    output["telemetry_uploads"].append(item)
        elif "/upgcxcode/" in url.path and any(h["name"].lower() == "range" and h["value"].startswith("bytes=0-") for h in request["headers"]):
            # Stream label only: intentionally omit the cid and signed URL.
            item["stream"] = url.path.rsplit("-1-", 1)[-1]
            item["mp4"] = mp4_init(body(content))
            output["media_init"].append(item)
    print(json.dumps(output, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main(Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).with_name("pip.har"))
