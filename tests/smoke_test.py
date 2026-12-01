#Queried ChatGPT for the following script
#Needs a bunch of environmental variables for the test, which can be found in the example txt file


import os
import socket

import pytest
import requests


# --------------------------------------------------
# Configuration
# --------------------------------------------------

FRONTEND_URL = os.getenv("FRONTEND_URL")
AI_HEALTH_URL = os.getenv("AI_HEALTH_URL")
RAG_QUERY_URL = os.getenv("RAG_QUERY_URL")

RAG_QUESTION = os.getenv("RAG_QUESTION")
EXPECTED_ANSWER = os.getenv("EXPECTED_ANSWER")
EXPECTED_SOURCE = os.getenv("EXPECTED_SOURCE")

RAG_API_KEY = os.getenv("RAG_API_KEY", "")
PUBLIC_TARGET_HOST = os.getenv("PUBLIC_TARGET_HOST")

BLOCKED_PORTS = [
    int(port.strip())
    for port in os.getenv(
        "BLOCKED_PORTS", "8000,5432,6333"
    ).split(",")
    if port.strip()
]

TIMEOUT = int(os.getenv("REQUEST_TIMEOUT", "10"))


def require_config(*values):
    if any(not value for value in values):
        pytest.skip("Required environment configuration missing")


# --------------------------------------------------
# TEST 1: Frontend availability through GCP LB
# --------------------------------------------------

def test_frontend_load_balancer():
    require_config(FRONTEND_URL)

    response = requests.get(
        FRONTEND_URL,
        timeout=TIMEOUT
    )

    assert response.status_code == 200, (
        f"Frontend unavailable: HTTP {response.status_code}"
    )

    assert len(response.content) > 0, (
        "Frontend returned an empty response"
    )

    print("PASS: Frontend reachable through load balancer")


# --------------------------------------------------
# TEST 2: AI inference tier health
# --------------------------------------------------
#I think we could change this one a bit to match what we have in the compose

def test_ai_inference_health():
    require_config(AI_HEALTH_URL)

    response = requests.get(
        AI_HEALTH_URL,
        timeout=TIMEOUT
    )

    assert response.status_code == 200, (
        f"AI health check failed: HTTP {response.status_code}"
    )

    data = response.json()

    assert data.get("status") == "healthy", (
        f"AI service is unhealthy: {data}"
    )

    print("PASS: AI inference service is healthy")


# --------------------------------------------------
# TEST 3: RAG known-answer functional validation
# --------------------------------------------------

def test_rag_known_answer_and_citation():
    require_config(
        RAG_QUERY_URL,
        RAG_QUESTION,
        EXPECTED_ANSWER,
        EXPECTED_SOURCE
    )

    headers = {"Content-Type": "application/json"}

    if RAG_API_KEY:
        headers["Authorization"] = f"Bearer {RAG_API_KEY}"

    payload = {
        "question": RAG_QUESTION
    }

    response = requests.post(
        RAG_QUERY_URL,
        json=payload,
        headers=headers,
        timeout=60
    )

    assert response.status_code == 200, (
        f"RAG query failed: HTTP {response.status_code}"
    )

    result = response.json()

    answer = result.get("answer", "")

    citations = result.get("citations", [])

    assert isinstance(answer, str) and answer.strip(), (
        "RAG returned an empty answer"
    )

    assert EXPECTED_ANSWER.lower() in answer.lower(), (
        f"Expected fact not found in answer. "
        f"Expected: {EXPECTED_ANSWER}; Got: {answer}"
    )

    assert citations, (
        "RAG response contains no citations"
    )

    # Accept either a source string or a citation object.
    citation_sources = []

    for citation in citations:
        if isinstance(citation, str):
            citation_sources.append(citation)

        elif isinstance(citation, dict):
            citation_sources.extend([
                str(citation.get("source", "")),
                str(citation.get("filename", "")),
                str(citation.get("document_name", ""))
            ])

    citation_text = " ".join(citation_sources).lower()

    assert EXPECTED_SOURCE.lower() in citation_text, (
        f"Expected source {EXPECTED_SOURCE} not cited. "
        f"Received citations: {citations}"
    )

    print("PASS: RAG returned the expected fact")
    print(f"PASS: Source citation verified: {EXPECTED_SOURCE}")


# --------------------------------------------------
# TEST 4: Public inference/database port exposure
# --------------------------------------------------

def test_internal_ports_blocked_from_internet():
    require_config(PUBLIC_TARGET_HOST)

    # Resolve target first so DNS failure cannot be
    # mistaken for a successful firewall test.
    addresses = socket.getaddrinfo(
        PUBLIC_TARGET_HOST,
        None,
        type=socket.SOCK_STREAM
    )

    target_ips = list({
        address[4][0] for address in addresses
    })

    assert target_ips, "Public target did not resolve"

    for port in BLOCKED_PORTS:

        publicly_accessible = False

        for ip in target_ips:
            try:
                with socket.create_connection(
                    (ip, port),
                    timeout=3
                ):
                    publicly_accessible = True
                    break

            except (ConnectionRefusedError, TimeoutError, OSError):
                continue

        assert not publicly_accessible, (
            f"SECURITY FAILURE: Port {port} is publicly reachable "
            f"on {PUBLIC_TARGET_HOST}"
        )

        print(
            f"PASS: Port {port} is not publicly reachable"
        )


