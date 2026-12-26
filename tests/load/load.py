#!/usr/bin/env python3
"""Générateur de charge HTTP sans dépendance. Affiche un bilan JSON : codes, versions et latences.

Exemples :
  load.py http://localhost:8080 --requests 2000 --concurrency 10
  load.py http://localhost:8080 --duration 60 --rate 20
"""

import argparse
import collections
import http.client
import json
import threading
import time
import urllib.parse

parser = argparse.ArgumentParser()
parser.add_argument("url")
parser.add_argument("--requests", type=int, help="nombre total de requêtes")
parser.add_argument("--duration", type=float, help="durée en secondes (avec --rate)")
parser.add_argument("--rate", type=float, default=0, help="requêtes par seconde ; 0 = sans limite")
parser.add_argument("--concurrency", type=int, default=10)
parser.add_argument("--sku", default="LAPTOP-01")
parser.add_argument("--timeline", help="fichier CSV recevant une ligne par requête")
args = parser.parse_args()

total = args.requests or int(args.duration * args.rate)
target = urllib.parse.urlsplit(args.url)
body = json.dumps({"customer": "Charge", "sku": args.sku, "quantity": 1})
lock = threading.Lock()
results = []
counter = iter(range(total))
start = time.monotonic()


def send(connection):
    connection.request("POST", "/api/orders", body, {"Content-Type": "application/json"})
    response = connection.getresponse()
    payload = response.read()
    version = json.loads(payload).get("serviceVersion", "?") if response.status == 201 else "-"
    return response.status, version


def worker():
    connection = http.client.HTTPConnection(target.hostname, target.port or 80, timeout=10)
    while True:
        with lock:
            index = next(counter, None)
        if index is None:
            return
        if args.rate:
            time.sleep(max(0.0, start + index / args.rate - time.monotonic()))
        begin = time.monotonic()
        try:
            status, version = send(connection)
        except (OSError, http.client.HTTPException) as error:
            status, version = type(error).__name__, "-"
            connection.close()
        with lock:
            results.append((begin - start, status, version, (time.monotonic() - begin) * 1000))


threads = [threading.Thread(target=worker) for _ in range(args.concurrency)]
for thread in threads:
    thread.start()
for thread in threads:
    thread.join()
elapsed = time.monotonic() - start

if args.timeline:
    with open(args.timeline, "w") as file:
        file.write("seconde,code,version,latence_ms\n")
        for row in sorted(results):
            file.write("{:.3f},{},{},{:.1f}\n".format(*row))

latencies = sorted(row[3] for row in results)


def percentile(q):
    return round(latencies[min(len(latencies) - 1, int(q * len(latencies)))], 1)


print(
    json.dumps(
        {
            "requests": len(results),
            "seconds": round(elapsed, 1),
            "rps": round(len(results) / elapsed, 1),
            "status": dict(collections.Counter(str(row[1]) for row in results)),
            "versions": dict(collections.Counter(row[2] for row in results if row[2] != "-")),
            "latency_ms": {"p50": percentile(0.5), "p95": percentile(0.95), "p99": percentile(0.99)},
        }
    )
)
