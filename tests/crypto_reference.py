"""Referenzwerte für Backend/Crypto.luau (SHA-256, HMAC-SHA256, kanonisches JSON, X-Signature).

Die Kanonisierung entspricht canonicalizeJson aus @hc/shared: Objekt-Keys sortiert, keine Leerzeichen,
Unicode roh. Aufruf: python -I tests/crypto_reference.py  → vergleicht mit tests/crypto_vectors.luau.
"""
import hashlib
import hmac
import json


def canonical(value) -> str:
    if value is None or value == {} or value == "":
        return ""
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


body = {
    "serverId": "srv-1", "userId": "42", "category": "speedhack", "confidence": 0.9,
    "metadata": {"b": 1, "a": [1, 2, "äö\n\"x\""], "speed": 87.25},
}
canon = canonical(body)
body_hash = hashlib.sha256(canon.encode()).hexdigest()
payload = f"1795706400.9f8e7d6c5b4a3210fedcba.POST./api/roblox/v1/projects/prj_0123456789ab/detections.{body_hash}"
secret = "hcs_" + "ab" * 32

print("sha_empty", hashlib.sha256(b"").hexdigest())
print("sha_abc", hashlib.sha256(b"abc").hexdigest())
print("sha_long", hashlib.sha256(b"a" * 1000).hexdigest())
print("hmac_fox", hmac.new(b"key", b"The quick brown fox jumps over the lazy dog", hashlib.sha256).hexdigest())
print("hmac_longkey", hmac.new(b"k" * 100, b"data", hashlib.sha256).hexdigest())
print("canonical", canon)
print("signature", hmac.new(secret.encode(), payload.encode(), hashlib.sha256).hexdigest())
