#Queried ChatGPT for the following script
#Needs some reviewing

"""
First thoughts: A bit skeptical on all these libraries, could check to see where are used and change to 
"from x import y", also the names given to the replicas may not match, need to test the compose to find out.
"""
import concurrent.futures
import requests
import subprocess
import threading
import time
import json
import os


OLLAMA_REPLICAS = {
    "ollama-1": "http://localhost:11434",
    "ollama-2": "http://localhost:11435"
}

MODEL = "llama3.2:1b"
TOTAL_REQUESTS = 30
MAX_RETRIES = 5

healthy = {
    name: True for name in OLLAMA_REPLICAS
}

lock = threading.Lock()

results = {
    "success": 0,
    "failed": 0
}


def health_check(name, url):
    try:
        response = requests.get(
            f"{url}/api/tags",
            timeout=3
        )

        return response.status_code == 200

    except requests.RequestException:
        return False


def monitor_replicas():
    while True:
        for name, url in OLLAMA_REPLICAS.items():

            status = health_check(name, url)

            with lock:
                previous = healthy[name]
                healthy[name] = status

            if previous and not status:
                print(f"[HEALTH] {name} DOWN")

            elif not previous and status:
                print(f"[HEALTH] {name} RECOVERED")

        time.sleep(2)


def get_available_replica():
    with lock:
        for name, url in OLLAMA_REPLICAS.items():
            if healthy[name]:
                return name, url

    return None, None


def inference_request(request_id):

    for attempt in range(MAX_RETRIES):

        name, url = get_available_replica()

        if not url:
            time.sleep(1)
            continue

        try:
            response = requests.post(
                f"{url}/api/generate",
                json={
                    "model": MODEL,
                    "prompt": (
                        f"Explain high availability "
                        f"and AI failover. Request {request_id}"
                    ),
                    "stream": False
                },
                timeout=(5, 180)
            )

            response.raise_for_status()

            answer = response.json().get("response")

            if not answer:
                raise ValueError("Empty inference response")

            with lock:
                results["success"] += 1

            print(
                f"[SUCCESS] Request {request_id} "
                f"served by {name}"
            )

            return True

        except (
            requests.RequestException,
            ValueError,
            KeyError
        ) as error:

            print(
                f"[RETRY] Request {request_id}, "
                f"replica {name}: {error}"
            )

            with lock:
                healthy[name] = False

            time.sleep(1)

    with lock:
        results["failed"] += 1

    print(f"[FAILED] Request {request_id}")

    return False


def kill_replica():

    time.sleep(5)

    print("\n[FAILURE INJECTION] Killing ollama-1")

    subprocess.run(
        ["docker", "kill", "ollama-1"],
        check=True
    )


def main():

    print("================================")
    print("AI FAILOVER TEST WITHOUT HAPROXY")
    print("================================")

    # Wait for initial health.
    for attempt in range(60):

        if all(
            health_check(name, url)
            for name, url in OLLAMA_REPLICAS.items()
        ):
            break

        time.sleep(2)

    else:
        print("FAIL: Replicas not ready")
        return

    print("PASS: Both replicas initially healthy")

    # Start continuous health monitoring.
    monitor = threading.Thread(
        target=monitor_replicas,
        daemon=True
    )
    monitor.start()

    # Schedule failure injection.
    killer = threading.Thread(
        target=kill_replica
    )
    killer.start()

    print("\nStarting concurrent inference requests...")

    with concurrent.futures.ThreadPoolExecutor(
        max_workers=10
    ) as executor:

        futures = [
            executor.submit(inference_request, i)
            for i in range(TOTAL_REQUESTS)
        ]

        concurrent.futures.wait(futures)

    killer.join()

    print("\nWaiting for automatic recovery...")

    recovered = False

    for attempt in range(90):

        if health_check(
            "ollama-1",
            OLLAMA_REPLICAS["ollama-1"]
        ):
            recovered = True
            break

        time.sleep(2)

    # Final validation.
    print("\n================================")
    print("FAILOVER TEST RESULTS")
    print("================================")

    print("Total requests:", TOTAL_REQUESTS)
    print("Successful:", results["success"])
    print("Failed:", results["failed"])
    print("Replica 1 recovered:", recovered)

    if (
        results["success"] == TOTAL_REQUESTS
        and results["failed"] == 0
        and recovered
    ):
        print("\nOVERALL RESULT: PASS")
    else:
        print("\nOVERALL RESULT: FAIL")


if __name__ == "__main__":
    main()
