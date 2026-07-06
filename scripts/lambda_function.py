import json
import os
import boto3
import base64
import urllib.request
import urllib.error
import ssl

OPENSEARCH_ENDPOINT = os.environ["OPENSEARCH_ENDPOINT"]
OPENSEARCH_ADMIN_USER = os.environ["OPENSEARCH_ADMIN_USER"]
SECRET_NAME = os.environ["OPENSEARCH_PASSWORD_SECRET"]

ctx = ssl.create_default_context()

def get_password():
    client = boto3.client("secretsmanager")
    resp = client.get_secret_value(SecretId=SECRET_NAME)
    return json.loads(resp["SecretString"])["password"]

def es_request(method, path, body=None):
    password = get_password()
    url = f"https://{OPENSEARCH_ENDPOINT}/{path}"
    auth_str = f"{OPENSEARCH_ADMIN_USER}:{password}"
    auth_bytes = auth_str.encode("utf-8")
    auth_header = base64.b64encode(auth_bytes).decode("utf-8")
    headers = {
        "Content-Type": "application/json",
        "Authorization": f"Basic {auth_header}",
    }
    data = None
    if body is not None:
        data = json.dumps(body).encode("utf-8")
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        resp = urllib.request.urlopen(req, context=ctx, timeout=30)
        return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        raise Exception(f"OpenSearch error {e.code}: {e.read().decode('utf-8')}")

SAMPLE_ITEMS = [
    {"title": "CloudSync Pro", "description": "Enterprise cloud file synchronization and backup solution", "category": "Productivity", "price": 29.99, "rating": 4.5, "vendor": "CloudTech Inc"},
    {"title": "DataVault Security Suite", "description": "Advanced encryption and data loss prevention for businesses", "category": "Security", "price": 49.99, "rating": 4.8, "vendor": "SecureShield Corp"},
    {"title": "QuickBooks Analytics", "description": "Real-time business intelligence and financial analytics platform", "category": "Analytics", "price": 39.99, "rating": 4.2, "vendor": "FinData Labs"},
    {"title": "DevOps Pipeline Manager", "description": "CI/CD automation with multi-cloud deployment support", "category": "Developer Tools", "price": 59.99, "rating": 4.7, "vendor": "CodeFlow Inc"},
    {"title": "MarketPulse CRM", "description": "Customer relationship management with AI-driven insights", "category": "Sales", "price": 34.99, "rating": 4.3, "vendor": "PulseSoft"},
    {"title": "CloudCost Optimizer", "description": "AWS/Azure/GCP cost analysis and optimization tool", "category": "FinOps", "price": 19.99, "rating": 4.1, "vendor": "OptiCloud"},
    {"title": "AutoScale Engine", "description": "Intelligent auto-scaling for containerized workloads", "category": "Infrastructure", "price": 44.99, "rating": 4.6, "vendor": "ScaleUp Systems"},
    {"title": "LogShield SIEM", "description": "Security information and event management platform", "category": "Security", "price": 69.99, "rating": 4.9, "vendor": "SecureShield Corp"},
    {"title": "DataMesh Lake", "description": "Data lakehouse with real-time streaming and batch processing", "category": "Data", "price": 89.99, "rating": 4.4, "vendor": "DataStream Technologies"},
    {"title": "API Gateway Pro", "description": "Full lifecycle API management with rate limiting and analytics", "category": "Developer Tools", "price": 24.99, "rating": 4.0, "vendor": "CodeFlow Inc"},
]

INDEX_NAME = "marketplace_items"

def lambda_handler(event, context):
    action = event.get("action", "index")

    if action == "index":
        return index_data()
    elif action == "search":
        query = event.get("query", {})
        return search_data(query)
    elif action == "delete_index":
        return delete_index()
    else:
        return {"statusCode": 400, "body": f"Unknown action: {action}"}

def index_data():
    try:
        es_request("DELETE", INDEX_NAME)
    except Exception:
        pass

    index_body = {
        "settings": {"number_of_shards": 1, "number_of_replicas": 0},
        "mappings": {
            "properties": {
                "title": {"type": "text", "analyzer": "standard"},
                "description": {"type": "text", "analyzer": "standard"},
                "category": {"type": "keyword"},
                "price": {"type": "float"},
                "rating": {"type": "float"},
                "vendor": {"type": "keyword"},
            }
        },
    }
    es_request("PUT", INDEX_NAME, index_body)

    indexed = []
    for i, item in enumerate(SAMPLE_ITEMS):
        resp = es_request("POST", f"{INDEX_NAME}/_doc/{i + 1}", item)
        indexed.append({"id": i + 1, "title": item["title"], "result": resp.get("result")})

    es_request("POST", f"{INDEX_NAME}/_refresh")

    count = es_request("GET", f"{INDEX_NAME}/_count")
    total = count.get("count", 0)

    return {"statusCode": 200, "body": {"indexed": indexed, "total_documents": total, "index": INDEX_NAME}}

def search_data(query):
    search_body = {"query": {"bool": {"must": []}}}
    for key, value in query.items():
        if key in ("title", "description", "category", "vendor"):
            search_body["query"]["bool"]["must"].append({"match": {key: value}})

    resp = es_request("POST", f"{INDEX_NAME}/_search", search_body)

    hits = resp.get("hits", {}).get("hits", [])
    results = []
    for hit in hits:
        results.append({"id": hit["_id"], "score": hit["_score"], "source": hit["_source"]})

    total_hits = resp.get("hits", {}).get("total", {}).get("value", 0)

    return {"statusCode": 200, "body": {"total_hits": total_hits, "results": results}}

def delete_index():
    try:
        es_request("DELETE", INDEX_NAME)
        return {"statusCode": 200, "body": {"message": f"Index {INDEX_NAME} deleted"}}
    except Exception as e:
        return {"statusCode": 404, "body": {"message": f"Index {INDEX_NAME} not found or error: {str(e)}"}}
