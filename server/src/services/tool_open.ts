/** Delivered beside every encrypted tool: opens it with the usage code. Python 3 standard library only. */
export const OPEN_PY = String.raw`#!/usr/bin/env python3
"""Opens a SHUELA licensed tool:  python3 open.py "SHU-XXXXX-..."

It checks the usage code, asks the SHUELA server whether the code is still free to use (when there is a
connection), decrypts tool.shuela into a new temporary folder and prints where that is. It sends only the
licence id, a fingerprint of the code and a random id made for this machine.
"""
import base64, hashlib, hmac, io, json, os, re, secrets, ssl, struct, sys, tempfile, time, urllib.error, urllib.request, zipfile

HERE = os.path.dirname(os.path.abspath(__file__))


def stop(message):
    print(message)
    sys.exit(2)


def sha(*parts):
    return hashlib.sha256(b"".join(parts)).digest()


def mac(key, *parts):
    return hmac.new(key, b"".join(parts), hashlib.sha256).digest()


def xor(data, key):
    n = len(data)
    return (int.from_bytes(data, "big") ^ int.from_bytes(key, "big")).to_bytes(n, "big") if n else b""


def machine():
    path = os.path.join(os.path.expanduser("~"), ".shuela-id")
    try:
        with open(path) as f:
            return f.read().strip()[:64]
    except OSError:
        pass
    value = secrets.token_hex(16)
    try:
        with open(path, "w") as f:
            f.write(value)
    except OSError:
        pass
    return value


def ask_server(head, raw):
    """The server's answer, or None when it cannot be reached from here."""
    body = json.dumps({"license": head["l"], "code": hashlib.sha256(raw).hexdigest(), "env": machine()}).encode()
    try:
        ctx = ssl.create_default_context()
        if head.get("c"):
            ctx.load_verify_locations(cadata=head["c"])
        req = urllib.request.Request(head["a"] + "/api/v1/tools/activate", data=body, headers={"content-type": "application/json"})
        with urllib.request.urlopen(req, timeout=12, context=ctx) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        try:
            error = json.loads(e.read())["error"]
        except Exception:
            return None
        if str(error.get("code", "")).startswith("tool_"):
            stop(error.get("message") or "تعذّر فتح الأداة")
        return None
    except Exception:
        return None


def main():
    if len(sys.argv) < 2:
        stop("اكتب كود الاستخدام من تطبيق شعلة: python3 open.py \"SHU-...\"")
    with open(os.path.join(HERE, "tool.shuela"), "rb") as f:
        blob = f.read()
    if blob[:8] != b"SHUELA1\0":
        stop("الملف تالف. نزّل الأداة من تطبيق شعلة مرة أخرى.")
    nonce, size = blob[8:24], struct.unpack(">I", blob[24:28])[0]
    front = 28 + size
    head = json.loads(xor(blob[28:front], hashlib.shake_256(b"shuela-head" + nonce).digest(size)))

    text = re.sub(r"[^A-Z2-7]", "", re.sub(r"^\W*SHU\W*", "", " ".join(sys.argv[1:]).upper()))
    try:
        raw = base64.b32decode(text + "=" * (-len(text) % 8))
    except Exception:
        raw = b""
    wrong = "الكود غير صحيح لهذه النسخة. انسخ كود الاستخدام من تطبيق شعلة مرة أخرى، وتأكد أن الملف هو آخر ملف نزّلته."
    if len(raw) != 28:
        stop(wrong)
    opened = xor(raw[4:24], sha(b"shuela-code", raw[:4])[:20])
    key, exp = opened[:16], opened[16:]
    if not hmac.compare_digest(mac(key, exp, raw[:4], head["l"].encode())[:4], raw[24:]):
        stop(wrong)
    if time.time() > struct.unpack(">I", exp)[0] * 60 + 300:
        stop("انتهت مدة هذا الكود. افتح تطبيق شعلة على هاتفك ثم «أدواتي» وانسخ كودًا جديدًا.")

    answer = ask_server(head, raw)
    if head.get("x"):
        if not answer or not answer.get("share"):
            stop("هذه الأداة تحتاج اتصالًا بخادم شعلة لفتحها، ولا يوجد اتصال من هذه المحادثة. استخدمها في مساعد يسمح بالاتصال بالإنترنت.")
        key = sha(key, base64.b64decode(answer["share"]))

    cipher, tag = blob[front:-32], blob[-32:]
    if not hmac.compare_digest(mac(mac(key, b"mac", nonce), blob[:front], cipher), tag):
        stop("الملف تالف أو ناقص. نزّل الأداة من تطبيق شعلة مرة أخرى.")
    enc, step, plain = mac(key, b"enc", nonce), 1 << 20, []
    for i in range(0, len(cipher), step):
        part = cipher[i:i + step]
        plain.append(xor(part, hashlib.shake_256(enc + struct.pack(">I", i // step)).digest(len(part))))

    root = tempfile.mkdtemp(prefix="shuela-")
    unpack(b"".join(plain), root, True)
    print("OK")
    print("Tool: %s | Licensed to: %s | Licence: %s" % (head["t"], head["h"], head["s"]))
    print("Opened in: " + root)
    for base, _, names in sorted(os.walk(root)):
        for n in sorted(names):
            print("  " + os.path.relpath(os.path.join(base, n), root))


def unpack(data, root, inner):
    base = os.path.realpath(root)
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        for item in z.infolist():
            path = os.path.realpath(os.path.join(base, item.filename))
            if item.is_dir() or not path.startswith(base + os.sep):
                continue
            content = z.read(item)
            if inner and item.filename.lower().endswith((".zip", ".skill")):
                try:
                    unpack(content, os.path.splitext(path)[0], False)
                    continue
                except zipfile.BadZipFile:
                    pass
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "wb") as f:
                f.write(content)


main()
`;
