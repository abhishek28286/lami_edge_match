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

R2_PUBLIC_URL = (
    os.environ.get(
        "R2_PUBLIC_URL",
        "https://pub-e0ec64cdb6d3479988696168424e40b5.r2.dev",
    )
    .strip()
    .rstrip("/")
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
    if not SUPABASE_URL.startswith("https://"):
        raise RuntimeError(f"Invalid SUPABASE_URL format: {SUPABASE_URL!r}")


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


def _normalize_category(item: dict) -> str:
    raw = (
        item.get("category")
        or item.get("type")
        or item.get("finish_type")
        or "solid"
    )
    val = str(raw).strip().lower()
    if "text" in val:
        return "texture"
    if "solid" in val:
        return "solid"
    return val or "solid"


def _normalize_brand_key(value: str) -> str:
    return " ".join(str(value or "").strip().lower().replace("_", " ").split())


def _encode_r2_key(key: str) -> str:
    cleaned = key.replace("[", "_").replace("]", "_").strip("/")
    parts = [urllib.parse.quote(p, safe="-_.~") for p in cleaned.split("/") if p]
    return "/".join(parts)


def _extract_patch_lab(file_storage, crop_x: float, crop_y: float):
    img = cv2.imdecode(
        np.frombuffer(file_storage.read(), np.uint8), cv2.IMREAD_COLOR
    )
    if img is None:
        return None
    h, w, _ = img.shape
    cx = int(crop_x * w)
    cy = int(crop_y * h)
    patch = img[
        max(0, cy - 30) : min(h, cy + 30),
        max(0, cx - 30) : min(w, cx + 30),
    ]
    if patch.size == 0:
        patch = img
    return np.mean(cv2.cvtColor(patch, cv2.COLOR_BGR2LAB), axis=(0, 1))


def _rank_matches(items: list, mean_lab, selected_brands: list, selected_type: str, max_dist: float):
    brand_set = {_normalize_brand_key(b) for b in selected_brands if b.strip()}
    filtered_count = 0
    scored = []

    for item in items:
        if not isinstance(item, dict):
            continue
        item_brand = _normalize_brand_key(item.get("brand", ""))
        if brand_set and item_brand not in brand_set:
            continue

        item_type = _normalize_category(item)
        if selected_type and item_type != selected_type:
            continue

        filtered_count += 1
        mean_lab_ref = item.get("mean_lab")
        if mean_lab_ref is None:
            continue

        lab_dist = float(np.linalg.norm(mean_lab - np.asarray(mean_lab_ref, dtype=np.float32)))
        if lab_dist > max_dist:
            continue

        filename = str(item.get("filename") or "").strip()
        if filename and not filename.lower().endswith((".jpg", ".jpeg", ".png", ".webp")):
            filename = f"{filename}.jpg"

        scored.append({
            "name": item.get("name"),
            "filename": filename,
            "brand": item.get("brand"),
            "category": item_type,
            "score": float(max(0.0, 1.0 - (lab_dist / max_dist))),
        })

    scored.sort(key=lambda x: x["score"], reverse=True)
    return scored[:5], filtered_count


def load_data():
    global loaded_all_laminates, loaded_edge_swatches
    lam_path = os.path.join(BASE_DIR, "laminates_index.pkl")
    edge_path = os.path.join(BASE_DIR, "edge_swatches_index.pkl")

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
        "r2_assets_url": R2_PUBLIC_URL,
        "supabase_leads_configured": bool(
            SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY
        ),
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

        return jsonify({
            "laminate_brands": sorted(list(lam_brands)),
            "edge_brands": sorted(list(edge_brands)),
        }), 200
    except Exception as e:
        print(f"Error in get_brands: {e}")
        return jsonify({"error": str(e)}), 500


def _build_item_list(source_items: list, brand: str, category_filter: str):
    target_brand = _normalize_brand_key(brand)
    items = []
    for item in source_items:
        if not isinstance(item, dict):
            continue
        if _normalize_brand_key(item.get("brand", "")) != target_brand:
            continue
        cat = _normalize_category(item)
        if category_filter and cat != category_filter:
            continue
        filename = str(item.get("filename") or "").strip()
        if filename and not filename.lower().endswith((".jpg", ".jpeg", ".png", ".webp")):
            filename = f"{filename}.jpg"
        items.append({
            "filename": filename,
            "name": item.get("name", ""),
            "brand": item.get("brand", ""),
            "category": cat,
        })
    return items


@app.route("/get_laminate_list", methods=["GET"])
def get_laminate_list():
    brand = (request.args.get("brand") or "").strip()
    if not brand:
        return jsonify({"error": "Brand is required", "items": []}), 400
    category_filter = (
        request.args.get("type") or request.args.get("category") or ""
    ).strip().lower()
    try:
        brand_items = _build_item_list(loaded_all_laminates, brand, category_filter)
        return jsonify({"items": brand_items}), 200
    except Exception as e:
        return jsonify({"error": str(e)}), 500


@app.route("/get_edge_list", methods=["GET"])
def get_edge_list():
    brand = (request.args.get("brand") or "").strip()
    if not brand:
        return jsonify({"error": "Brand is required", "items": []}), 400
    category_filter = (
        request.args.get("type") or request.args.get("category") or ""
    ).strip().lower()
    try:
        brand_items = _build_item_list(loaded_edge_swatches, brand, category_filter)
        return jsonify({"items": brand_items}), 200
    except Exception as e:
        return jsonify({"error": str(e)}), 500


def _resolve_r2_redirect(prefix: str, brand: str, category: str, filename: str):
    cat = (category or "solid").strip().lower()
    clean_file = urllib.parse.unquote(filename or "").strip()
    candidates = [clean_file]
    if clean_file and not clean_file.lower().endswith((".jpg", ".jpeg", ".png", ".webp")):
        candidates.append(f"{clean_file}.jpg")

    cat_candidates = [cat, "texture" if cat == "solid" else "solid"]
    keys_to_try = []
    for c in cat_candidates:
        for fn in candidates:
            rel = fn if fn.startswith(f"{brand}/") else f"{brand}/{c}/{fn}"
            keys_to_try.append(_encode_r2_key(f"{prefix}/{rel}"))

    # Fast HEAD check on primary candidate, fallback if 404
    for encoded_key in keys_to_try[:-1]:
        url = f"{R2_PUBLIC_URL}/{encoded_key}"
        try:
            req = urllib.request.Request(url, method="HEAD")
            with urllib.request.urlopen(req, timeout=4) as resp:
                if resp.status == 200:
                    return redirect(url, code=302)
        except Exception:
            continue

    final_url = f"{R2_PUBLIC_URL}/{keys_to_try[-1]}"
    return redirect(final_url, code=302)


@app.route("/laminate/<brand>/<category>/<filename>", methods=["GET"])
def get_lam_image(brand, category, filename):
    return _resolve_r2_redirect("laminate", brand, category, filename)


@app.route("/edge/<brand>/<category>/<filename>", methods=["GET"])
def get_edge_image(brand, category, filename):
    return _resolve_r2_redirect("edge", brand, category, filename)


@app.route("/match_laminate", methods=["POST"])
def match_laminate():
    try:
        brands_param = request.form.get("brands", "")
        selected_brands = (
            [b.strip() for b in brands_param.split(",")] if brands_param else []
        )
        selected_type = (
            request.form.get("type") or request.form.get("category") or ""
        ).strip().lower()
        crop_x = float(request.form.get("crop_x", 0.5))
        crop_y = float(request.form.get("crop_y", 0.5))

        if "image" not in request.files:
            return jsonify({"error": "No image uploaded"}), 400

        mean_lab = _extract_patch_lab(request.files["image"], crop_x, crop_y)
        if mean_lab is None:
            return jsonify({"error": "Invalid image"}), 400

        results, filtered_count = _rank_matches(
            loaded_all_laminates, mean_lab, selected_brands, selected_type, 140.0
        )
        return jsonify({
            "matches": results,
            "filtered_count": filtered_count,
            "type_filter_applied": selected_type or None,
        }), 200
    except Exception as e:
        return jsonify({"error": str(e)}), 500


@app.route("/match", methods=["POST"])
def match_uploaded():
    try:
        brands_param = request.form.get("brands", "")
        selected_brands = (
            [b.strip() for b in brands_param.split(",")] if brands_param else []
        )
        selected_type = (
            request.form.get("type") or request.form.get("category") or ""
        ).strip().lower()
        crop_x = float(request.form.get("crop_x", 0.5))
        crop_y = float(request.form.get("crop_y", 0.5))

        if "image" not in request.files:
            return jsonify({"error": "No image uploaded"}), 400

        mean_lab = _extract_patch_lab(request.files["image"], crop_x, crop_y)
        if mean_lab is None:
            return jsonify({"error": "Invalid image"}), 400

        results, filtered_count = _rank_matches(
            loaded_edge_swatches, mean_lab, selected_brands, selected_type, 120.0
        )
        return jsonify({
            "matches": results,
            "filtered_count": filtered_count,
            "type_filter_applied": selected_type or None,
        }), 200
    except Exception as e:
        return jsonify({"error": str(e)}), 500


if __name__ == "__main__":
    port = int(os.environ.get("PORT", 5000))
    app.run(host="0.0.0.0", port=port)
