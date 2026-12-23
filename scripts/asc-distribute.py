#!/usr/bin/env python3
"""Hand a freshly uploaded build to the internal TestFlight testers automatically.

The CI uploads the build to App Store Connect, but an upload alone never reaches a phone: a
build shows up in the TestFlight app only once it is attached to a beta group whose testers
have access. Without that step a build sits in ASC and no one is notified. This script:

  distribute <bundleId> <buildNumber>   wait for the build to finish processing, then add it
                                         to every internal beta group of the app

Internal groups need no Beta App Review, so internal testers get the build the moment it is
attached. If the app has no internal group yet (a one-time owner setup in App Store Connect),
the script says so and exits 0 — the build is still uploaded, just not auto-distributed.

Needs ASC_KEY_ID, ASC_ISSUER_ID and ~/private_keys/AuthKey_<id>.p8. Python stdlib + openssl.
"""
import base64, json, os, subprocess, sys, time, urllib.request, urllib.error

API = "https://api.appstoreconnect.apple.com/v1"
PROCESS_TIMEOUT = 20 * 60  # how long to wait for Apple to finish processing the build
POLL_EVERY = 20


def b64url(b: bytes) -> str:
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


def der_to_raw(sig: bytes) -> bytes:
    # ECDSA DER: 30 len 02 lenR R 02 lenS S -> fixed 32-byte R || S
    i = 2 if sig[1] < 0x80 else 2 + (sig[1] & 0x7F)
    out = b""
    for _ in range(2):
        assert sig[i] == 0x02
        n = sig[i + 1]
        v = sig[i + 2:i + 2 + n].lstrip(b"\x00")
        out += v.rjust(32, b"\x00")
        i += 2 + n
    return out


def token() -> str:
    kid, iss = os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"]
    key = os.path.expanduser(f"~/private_keys/AuthKey_{kid}.p8")
    head = b64url(json.dumps({"alg": "ES256", "kid": kid, "typ": "JWT"}).encode())
    now = int(time.time())
    body = b64url(json.dumps({"iss": iss, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}).encode())
    signing_input = f"{head}.{body}".encode()
    der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key], input=signing_input,
                         capture_output=True, check=True).stdout
    return f"{head}.{body}.{b64url(der_to_raw(der))}"


NOT_YET = object()


def api(method: str, path: str, body=None, not_found_ok=False):
    data = json.dumps(body).encode() if body is not None else None
    headers = {"Authorization": f"Bearer {token()}"}
    if data is not None:
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(API + path, method=method, data=data, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            raw = r.read()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")
        if e.code == 404 and not_found_ok:
            return NOT_YET
        raise SystemExit(f"ASC API {method} {path} failed: {e.code} {detail}")


def app_id(bundle_id: str) -> str:
    page = api("GET", f"/apps?filter[bundleId]={bundle_id}&fields[apps]=bundleId&limit=1")
    if not page["data"]:
        raise SystemExit(f"No app in App Store Connect for bundle id {bundle_id}")
    return page["data"][0]["id"]


def wait_for_build(app: str, version: str) -> str:
    """The build id once Apple reports it VALID (processed). Polls until then."""
    deadline = time.time() + PROCESS_TIMEOUT
    seen_state = None
    while time.time() < deadline:
        page = api("GET", f"/builds?filter[app]={app}&filter[version]={version}"
                          "&fields[builds]=version,processingState&limit=1")
        rows = page.get("data", [])
        if rows:
            state = rows[0]["attributes"]["processingState"]
            if state != seen_state:
                print(f"build {version}: {state}")
                seen_state = state
            if state == "VALID":
                return rows[0]["id"]
            if state in ("FAILED", "INVALID"):
                raise SystemExit(f"build {version} finished processing as {state}")
        else:
            print(f"build {version}: not registered yet, waiting…")
        time.sleep(POLL_EVERY)
    raise SystemExit(f"build {version} still processing after {PROCESS_TIMEOUT // 60} min; "
                     "it will auto-distribute to internal testers once Apple finishes.")


def internal_groups(app: str):
    groups, path = [], (f"/betaGroups?filter[app]={app}&filter[isInternalGroup]=true"
                        "&fields[betaGroups]=name,isInternalGroup,hasAccessToAllBuilds&limit=200")
    while path:
        page = api("GET", path)
        groups += page["data"]
        nxt = page.get("links", {}).get("next")
        path = nxt[len(API):] if nxt else None
    return groups


def attach(group: str, build: str, name: str):
    """A build that was just processed can be unknown to the groups for a few minutes (404)."""
    for _ in range(15):
        done = api("POST", f"/betaGroups/{group}/relationships/builds",
                   {"data": [{"type": "builds", "id": build}]}, not_found_ok=True)
        if done is not NOT_YET:
            return
        print(f"\"{name}\" doesn't know the build yet, waiting…")
        time.sleep(POLL_EVERY)
    raise SystemExit(f"\"{name}\" still doesn't know the build; run the distribute workflow later.")


def main():
    if len(sys.argv) != 4 or sys.argv[1] != "distribute":
        raise SystemExit("usage: asc-distribute.py distribute <bundleId> <buildNumber>")
    bundle_id, version = sys.argv[2], sys.argv[3]
    app = app_id(bundle_id)
    build = wait_for_build(app, version)

    groups = internal_groups(app)
    if not groups:
        print("::warning::No internal TestFlight group exists for this app. The build is uploaded "
              "but was not auto-distributed. One-time setup in App Store Connect: TestFlight -> "
              "add an Internal group with your testers; future builds will then auto-distribute.")
        return

    for g in groups:
        name = g["attributes"].get("name", g["id"])
        if g["attributes"].get("hasAccessToAllBuilds"):
            # Apple refuses to attach a build to such a group (422): it gets every build by itself.
            print(f"internal group \"{name}\" gets every build automatically")
            continue
        attach(g["id"], build, name)
        print(f"attached build {version} to internal group \"{name}\"")
    print(f"OK: build {version} distributed to {len(groups)} internal group(s).")


if __name__ == "__main__":
    main()
