import datetime as dt
import json
import os
import time
import urllib.error
import urllib.request
import uuid

BASE = "http://127.0.0.1:" + os.environ.get("SMOKE_PORT", "18080") + "/api/v1"
PASSWORD = "WasteLess-Dev-Only-2026!"

def call(method, route, expected=200, token=None, body=None, key=None):
    headers = {"Accept": "application/json"}
    if token:
        headers["Authorization"] = "Bearer " + token
    if key:
        headers["Idempotency-Key"] = key
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(BASE + route, method=method, headers=headers, data=data)
    try:
        rsp = urllib.request.urlopen(req, timeout=10)
    except urllib.error.HTTPError as error:
        rsp = error
    with rsp:
        raw = rsp.read()
        if rsp.status != expected:
            problem = json.loads(raw) if raw else {}
            raise AssertionError(f"{method} {route}: {rsp.status}, expected {expected}; {problem.get('code')}: {problem.get('detail')}")
        return json.loads(raw) if raw else None

def login(email):
    return call("POST", "/auth/login", body={"email": email, "password": PASSWORD})["accessToken"]

def create(title, start, token, quantity):
    return call("POST", "/businesses/me/offers", 201, token, {
        "title": title, "category": "bakery", "description": "Integration fixture",
        "originalPrice": 12, "price": 4, "quantity": quantity,
        "pickupStartAt": start.isoformat(), "pickupEndAt": (start + dt.timedelta(hours=2)).isoformat(),
        "imageAsset": "https://example.test/fixture.png",
    })

def order(offer, token):
    return call("POST", "/orders", 201, token, {
        "offerId": offer, "quantity": 1, "paymentMethod": "CARD",
    }, str(uuid.uuid4()))

customer = login("noa@wasteless.app")
business = login("freshbakery@wasteless.app")
now = dt.datetime.now(dt.timezone.utc)
bench = create("HTTP benchmark offer", now + dt.timedelta(hours=2), business, 1000)
first = order(bench["id"], customer)
cancelled = call("POST", f"/orders/{first['id']}/cancel", 200, customer,
                 {"reason": "Scratch verification"}, str(uuid.uuid4()))
assert cancelled["status"] == "CANCELED" and cancelled["refund"]["status"] == "SUCCEEDED"
assert call("GET", f"/businesses/me/offers/{bench['id']}", token=business)["available"] == 1000
print("PASS: customer order -> cancel -> successful refund -> stock restored", flush=True)

start = dt.datetime.now(dt.timezone.utc) + dt.timedelta(seconds=18)
offer = create("Scratch pickup offer", start, business, 10)
route = f"/businesses/me/offers/{offer['id']}"
assert call("POST", route + "/pause", token=business)["isPaused"]
call("GET", f"/offers/{offer['id']}", expected=404)
assert not call("POST", route + "/resume", token=business)["isPaused"]
assert call("GET", f"/offers/{offer['id']}")["id"] == offer["id"]
second = order(offer["id"], customer)
time.sleep(max(0, (start - dt.datetime.now(dt.timezone.utc)).total_seconds()) + 0.3)
completed = call("POST", f"/businesses/me/orders/{second['id']}/validate-pickup",
                 token=business, body={"code": second["code"]})
assert completed["status"] == "COMPLETED" and completed["isCompleted"]
print("PASS: create -> pause -> resume -> order -> validate pickup -> completed", flush=True)
print(f"OFFER_ID={bench['id']}")
