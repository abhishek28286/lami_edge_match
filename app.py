import json
import os
import pickle
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone

import cv2
import numpy as np
from flask import Flask, jsonify, redirect, request, send_from_directory
from flask_cors import CORS

app = Flask(__name__)
CORS(app)

loaded_all_laminates = []
loaded_edge_swatches = []

SUPABASE_PUBLIC_URL = (
    "https://ehyjgdqwkfzqcktxwudn.supabase.co/storage/v1/object/public/flazzor-assets"
)
SUPABASE_URL = os.environ.get("SUPABASE_URL", "").strip().rstrip("/")
SUPABASE_SERVICE_ROLE_KEY = os.environ.get("SUPABASE_SERVICE_ROLE_KEY", "").strip()

BASE_DIR = os.path.dirname(os.path.abspath(__file__))


def _supabase_headers(prefer: str | None = None) -> dict:
    headers = {
        "apikey": SUPABASE_SERVICE_ROLE_KEY,
        "Authorization": f"Bearer {SUPABASE_SERVICE_ROLE_KEY}",
        "Content-Type": "application/json",
    }
    if prefer:
        headers["Prefer"] = prefer
    return headers


def _check_supabase_config():
    if not SUPABASE_URL or not SUPABASE_SERVICE_ROLE_KEY:
        raise RuntimeError(
            "Missing SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY environment variable."
        )


def _save_lead_record(data: dict) -> dict:
    _check_supabase_config()

    received_at = datetime.now(timezone.utc).isoformat()
    record = {
        "event": str(data.get("event", "unknown")),
        "phone": str(data.get("phone", "")),
        "role": str(data.get("role", "")),
        "city": str(data.get("city", "")),
        "state": str(data.get("state", "")),
        "app_version": str(data.get("app_version", "")),
        "platform": str(data.get("platform", "")),
        "client_timestamp": str(
            data.get("timestamp") or data.get("client_timestamp") or ""
        ),
        "received_at": received_at,
    }

    table_url = f"{SUPABASE_URL}/rest/v1/woodmat_leads"
    req = urllib.request.Request(
        table_url,
        data=json.dumps(record, ensure_ascii=False).encode("utf-8"),
        headers=_supabase_headers(prefer="return=representation"),
        method="POST",
    )

    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            body = resp.read().decode("utf-8")
            saved_rows = json.loads(body) if body else []
            if isinstance(saved_rows, list) and saved_rows:
                return saved_rows[0]
            return record
    except urllib.error.HTTPError as e:
        err_body = e.read().decode("utf-8", errors="ignore")
        raise RuntimeError(f"Supabase insert failed ({e.code}): {err_body}") from e


def _fetch_lead_records(limit: int = 200) -> list:
    _check_supabase_config()

    query = urllib.parse.urlencode({
        "select": "*",
        "order": "received_at.desc",
        "limit": str(limit),
    })
    table_url = f"{SUPABASE_URL}/rest/v1/woodmat_leads?{query}"
    req = urllib.request.Request(
        table_url,
        headers=_supabase_headers(),
        method="GET",
    )

    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            body = resp.read().decode("utf-8")
            rows = json.loads(body) if body else []
            return rows if isinstance(rows, list) else []
    except urllib.error.HTTPError as e:
        err_body = e.read().decode("utf-8", errors="ignore")
        raise RuntimeError(f"Supabase fetch failed ({e.code}): {err_body}") from e


def load_data():
    global loaded_all_laminates, loaded_edge_swatches
    lam_path = os.path.join(BASE_DIR, "laminates_index.pkl")
    edge_path = os.path.join(BASE_DIR, "edge_swatches_index.pkl")

    # 1. Load Laminates
    try:
        if os.path.exists(lam_path):
            with open(lam_path, "rb") as f:
                data = pickle.load(f)
                if isinstance(data, dict):
                    loaded_all_laminates = (
                        data.get("all_laminates", [])
                        or data.get("items", [])
                        or data.get("laminates", [])
                    )
                elif isinstance(data, list):
                    loaded_all_laminates = data
    except Exception as e:
        print(f"Error loading laminates: {e}")

    # 2. Load Edge Swatches (Sabhi keys aur formats ko handle karne ke liye)
    try:
        if os.path.exists(edge_path):
            with open(edge_path, "rb") as f:
                data = pickle.load(f)
                if isinstance(data, dict):
                    loaded_edge_swatches = (
                        data.get("all_edge_swatches", [])
                        or data.get("edge_swatches", [])
                        or data.get("items", [])
                        or data.get("swatches", [])
                    )
                    if not loaded_edge_swatches and len(data) > 0:
                        for _, v in data.items():
                            if isinstance(v, list):
                                loaded_edge_swatches.extend(v)
                elif isinstance(data, list):
                    loaded_edge_swatches = data
    except Exception as e:
        print(f"Error loading edge swatches: {e}")

    print(
        f"DEBUG: Loaded {len(loaded_all_laminates)} laminates and {len(loaded_edge_swatches)} edge swatches."
    )


load_data()


@app.route("/", methods=["GET"])
def home():
    return jsonify({
        "status": "Flazzor Interior Backend is Running!",
        "laminates_loaded": len(loaded_all_laminates),
        "swatches_loaded": len(loaded_edge_swatches),
        "supabase_leads_configured": bool(SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY),
    }), 200


@app.route("/api/leads", methods=["POST"])
@app.route("/register_user", methods=["POST"])
def receive_leads():
    try:
        data = request.get_json(silent=True) or {}
        saved = _save_lead_record(data)
        return jsonify({"status": "ok", "saved": saved}), 200
    except Exception as e:
        print(f"Error saving lead: {e}")
        return jsonify({"status": "error", "error": str(e)}), 500


@app.route("/api/leads", methods=["GET"])
def view_leads():
    try:
        records = _fetch_lead_records(limit=200)
        return jsonify({"count": len(records), "leads": records}), 200
    except Exception as e:
        print(f"Error fetching leads: {e}")
        return jsonify({"error": str(e)}), 500


@app.route("/cutlist_optimizer", methods=["GET"])
def cutlist_optimizer():
    return send_from_directory(".", "cutlist.html")


@app.route("/get_brands", methods=["GET"])
def get_brands():
    try:
        lam_brands = {
            str(item.get("brand")).strip()
            for item in loaded_all_laminates
            if item and item.get("brand")
        }

        edge_brands = set()
        for item in loaded_edge_swatches:
            if item and isinstance(item, dict):
                b = item.get("brand")
                if b:
                    edge_brands.add(str(b).strip())

        print(f"DEBUG: Found Edge Brands Count -> {len(edge_brands)}")

        return jsonify({
            "laminate_brands": sorted(list(lam_brands)),
            "edge_brands": sorted(list(edge_brands)),
        }), 200
    except Exception as e:
        print(f"Error in get_brands: {e}")
        return jsonify({"error": str(e)}), 500


@app.route("/get_laminate_list", methods=["GET"])
def get_laminate_list():
    brand = request.args.get("brand")
    if not brand:
        return jsonify({"error": "Brand is required"}), 400
    try:
        brand_items = []
        for item in loaded_all_laminates:
            if str(item.get("brand", "")).strip() == str(brand).strip():
                brand_items.append({
                    "filename": item.get("filename", ""),
                    "name": item.get("name", ""),
                    "brand": item.get("brand", ""),
                    "category": item.get("category", "solid"),
                })
        return jsonify({"items": brand_items}), 200
    except Exception as e:
        return jsonify({"error": str(e)}), 500


@app.route("/get_edge_list", methods=["GET"])
def get_edge_list():
    brand = request.args.get("brand")
    if not brand:
        return jsonify({"error": "Brand is required"}), 400
    try:
        brand_items = []
        for item in loaded_edge_swatches:
            if str(item.get("brand", "")).strip() == str(brand).strip():
                brand_items.append({
                    "filename": item.get("filename", ""),
                    "name": item.get("name", ""),
                    "brand": item.get("brand", ""),
                    "category": item.get("category", "solid"),
                })
        return jsonify({"items": brand_items}), 200
    except Exception as e:
        return jsonify({"error": str(e)}), 500


@app.route("/laminate/<brand>/<category>/<filename>", methods=["GET"])
def get_lam_image(brand, category, filename):
    target_path = (
        f"{brand}/{category}/{filename}"
        if not filename.startswith(brand)
        else filename
    )
    safe_path = target_path.replace("[", "_").replace("]", "_")
    cloud_url = f"{SUPABASE_PUBLIC_URL}/laminate/{safe_path}"
    return redirect(cloud_url)


@app.route("/edge/<brand>/<category>/<filename>", methods=["GET"])
def get_edge_image(brand, category, filename):
    target_path = (
        f"{brand}/{category}/{filename}"
        if not filename.startswith(brand)
        else filename
    )
    safe_path = target_path.replace("[", "_").replace("]", "_")
    cloud_url = f"{SUPABASE_PUBLIC_URL}/edge/{safe_path}"
    return redirect(cloud_url)


@app.route("/match_laminate", methods=["POST"])
def match_laminate():
    try:
        brands_param = request.form.get("brands", "")
        selected_brands = (
            [b.strip() for b in brands_param.split(",")] if brands_param else []
        )
        crop_x = float(request.form.get("crop_x", 0.5))
        crop_y = float(request.form.get("crop_y", 0.5))

        if "image" not in request.files:
            return jsonify({"error": "No image uploaded"}), 400

        file = request.files["image"]
        img = cv2.imdecode(np.frombuffer(file.read(), np.uint8), cv2.IMREAD_COLOR)
        if img is None:
            return jsonify({"error": "Invalid image"}), 400

        h, w, _ = img.shape
        patch = img[
            max(0, int(crop_y * h) - 30) : min(h, int(crop_y * h) + 30),
            max(0, int(crop_x * w) - 30) : min(w, int(crop_x * w) + 30),
        ]
        mean_lab = np.mean(cv2.cvtColor(patch, cv2.COLOR_BGR2LAB), axis=(0, 1))

        results = []
        for lam in loaded_all_laminates:
            if str(lam.get("brand", "")).strip() not in selected_brands:
                continue
            lab_dist = np.linalg.norm(mean_lab - lam["mean_lab"])
            if lab_dist > 140.0:
                continue
            results.append({
                "name": lam.get("name"),
                "filename": lam.get("filename"),
                "brand": lam.get("brand"),
                "category": lam.get("category"),
                "score": float(max(0.0, 1.0 - (lab_dist / 140.0))),
            })

        results = sorted(results, key=lambda x: x["score"], reverse=True)[:5]
        return jsonify({"matches": results}), 200
    except Exception as e:
        return jsonify({"error": str(e)}), 500


@app.route("/match", methods=["POST"])
def match_uploaded():
    try:
        brands_param = request.form.get("brands", "")
        selected_brands = (
            [b.strip() for b in brands_param.split(",")] if brands_param else []
        )
        crop_x = float(request.form.get("crop_x", 0.5))
        crop_y = float(request.form.get("crop_y", 0.5))

        if "image" not in request.files:
            return jsonify({"error": "No image uploaded"}), 400

        file = request.files["image"]
        img = cv2.imdecode(np.frombuffer(file.read(), np.uint8), cv2.IMREAD_COLOR)
        if img is None:
            return jsonify({"error": "Invalid image"}), 400

        h, w, _ = img.shape
        patch = img[
            max(0, int(crop_y * h) - 30) : min(h, int(crop_y * h) + 30),
            max(0, int(crop_x * w) - 30) : min(w, int(crop_x * w) + 30),
        ]
        mean_lab = np.mean(cv2.cvtColor(patch, cv2.COLOR_BGR2LAB), axis=(0, 1))

        results = []
        for swatch in loaded_edge_swatches:
            if str(swatch.get("brand", "")).strip() not in selected_brands:
                continue
            lab_dist = np.linalg.norm(mean_lab - swatch["mean_lab"])
            if lab_dist > 120.0:
                continue
            results.append({
                "name": swatch.get("name"),
                "filename": swatch.get("filename"),
                "brand": swatch.get("brand"),
                "category": swatch.get("category"),
                "score": float(max(0.0, 1.0 - (lab_dist / 120.0))),
            })

        results = sorted(results, key=lambda x: x["score"], reverse=True)[:5]
        return jsonify({"matches": results}), 200
    except Exception as e:
        return jsonify({"error": str(e)}), 500


if __name__ == "__main__":
    port = int(os.environ.get("PORT", 5000))
    app.run(host="0.0.0.0", port=port)
