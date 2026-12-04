"""
Firebase Realtime Database → Supabase veri taşıma.

Tekrar çalıştırılabilir (upsert): aynı kayıt ikinci kez yazılırsa güncellenir,
kopya oluşmaz. Firebase'e sadece okuma yapılır, hiçbir şey silinmez.

Kullanım:
  python firebase_to_supabase.py <fb_json_klasörü> [--dry-run]

Klasörde firebase CLI ile alınmış şu dosyalar beklenir:
  fb_profiles.json fb_plans.json fb_specialDays.json fb_quickNotes.json
  fb_jar.json fb_library.json fb_places.json fb_mood.json fb_moodAnalysis.json

Gizli değerler repoda YOK; çalışırken okunur:
  ~/.supabase-token                 (Management API → service_role anahtarı)
  ~/.loveyaniask/drive-bridge-url   (profil fotoğrafları Drive'a)
  ~/.loveyaniask/drive-bridge-secret
"""

import json
import sys
import urllib.request
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path

PROJECT_REF = "wcalblacajfhmklqgnem"
SUPABASE_URL = f"https://{PROJECT_REF}.supabase.co"
HOME = Path.home()
# Türkiye 2016'dan beri sabit UTC+3. Özel günler yerel gece yarısı kaydedildiği
# için daha eski yıllarda da gün kaymaz.
TR = timezone(timedelta(hours=3))
JAR_NAMESPACE = uuid.UUID("6f1c3c3e-6b9a-4c55-9f3a-2f6a1f0c7a11")


def load(folder: Path, name: str):
    return json.loads((folder / f"fb_{name}.json").read_text(encoding="utf-8")) or {}


def http(method, url, headers, body=None):
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(url, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req) as res:
            raw = res.read().decode("utf-8")
            return res.status, (json.loads(raw) if raw else None)
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8")


def service_key():
    token = (HOME / ".supabase-token").read_text(encoding="utf-8").strip()
    status, keys = http("GET", f"https://api.supabase.com/v1/projects/{PROJECT_REF}/api-keys?reveal=true",
                        {"Authorization": f"Bearer {token}"})
    assert status == 200, f"api-keys: {status} {keys}"
    return next(k["api_key"] for k in keys if k["name"] == "service_role")


def ts(sec):
    return datetime.fromtimestamp(float(sec), tz=timezone.utc).isoformat() if sec is not None else None


def tr_date(sec):
    return datetime.fromtimestamp(float(sec), tz=TR).date().isoformat()


def build(folder: Path):
    rows = {}

    profiles = load(folder, "profiles")
    rows["members"] = [{"key": k, "bio": (v.get("bio") or "")} for k, v in profiles.items() if k in ("orhun", "sevval")]
    photos = {k: v.get("photo") for k, v in profiles.items() if v.get("photo")}

    rows["plans"] = [{
        "id": k, "title": v.get("title", ""), "starts_at": ts(v.get("date")), "note": v.get("note") or "",
        "remind_enabled": v.get("remindEnabled", True), "author_key": v.get("authorKey") or "orhun",
    } for k, v in load(folder, "plans").items()]

    rows["special_days"] = [{
        "id": k, "title": v.get("title", ""), "emoji": v.get("emoji") or "✨", "date": tr_date(v["date"]),
        "repeats_yearly": v.get("repeatsYearly", True),
    } for k, v in load(folder, "specialDays").items()]

    rows["quick_notes"] = [{
        "id": k, "text": v.get("text", ""), "author_key": v.get("authorKey") or "orhun", "created_at": ts(v.get("createdAt")),
    } for k, v in load(folder, "quickNotes").items()]

    jar = load(folder, "jar")
    cap = jar.get("capsule") or {}
    cycle_id = str(uuid.uuid5(JAR_NAMESPACE, str(cap.get("cycleStart"))))
    rows["jar_cycles"] = [{"id": cycle_id, "started_at": ts(cap.get("cycleStart")), "opened_at": ts(cap.get("openedAt"))}] if cap else []
    rows["jar_approvals"] = [{"cycle_id": cycle_id, "member_key": m, "approved": bool(a)}
                             for m, a in (cap.get("approvals") or {}).items()]
    rows["jar_notes"] = [{
        "id": k, "cycle_id": cycle_id, "text": v.get("text", ""), "author_key": v.get("authorKey") or "orhun",
        "created_at": ts(v.get("createdAt")),
    } for k, v in (jar.get("notes") or {}).items()]

    lib = load(folder, "library")
    rows["library_items"] = [{
        "id": k, "title": v.get("title", ""), "kind": v.get("kind"), "status": v.get("status") or "want",
        "poster_url": v.get("posterURL"), "overview": v.get("overview") or "", "note": v.get("note") or "",
        "added_by": v.get("addedBy") or "orhun", "added_at": ts(v.get("addedAt")),
    } for k, v in lib.items()]
    rows["library_ratings"] = [{"item_id": k, "member_key": m, "rating": int(r)}
                               for k, v in lib.items() for m, r in (v.get("ratings") or {}).items()]

    places = load(folder, "places").get("items") or {}
    rows["places"] = [{
        "id": k, "name": v.get("name", ""), "lat": v["latitude"], "lon": v["longitude"], "note": v.get("note") or "",
        "visited": v.get("visited", True), "visited_at": ts(v.get("dateVisited")),
        "legacy_photo_file": v.get("photoFileName"),
    } for k, v in places.items()]
    rows["place_ratings"] = [{"place_id": k, "member_key": m, "rating": int(r)}
                             for k, v in places.items() for m, r in (v.get("ratings") or {}).items()]

    rows["mood_entries"] = [{
        "day": day, "member_key": m, "mood": e.get("mood"), "legacy_photo_file": e.get("photoFileName"),
    } for day, users in load(folder, "mood").items() for m, e in users.items() if isinstance(e, dict)]

    latest = (load(folder, "moodAnalysis").get("latest") or {})
    rows["mood_analyses"] = [{
        "id": str(uuid.uuid5(JAR_NAMESPACE, "analysis-" + str(latest.get("generatedAt")))),
        "text": latest["text"], "generated_at": ts(float(latest.get("generatedAt", 0)) / 1000),
    }] if latest.get("text") else []

    # Yer tutucu tarih alanları None ise varsayılanı DB versin.
    for table in rows.values():
        for r in table:
            for key in [k for k, v in r.items() if v is None and k in ("created_at", "added_at", "visited_at", "started_at")]:
                del r[key]
    return rows, photos


ORDER = [
    ("members", "key"), ("plans", "id"), ("special_days", "id"), ("quick_notes", "id"),
    ("jar_cycles", "id"), ("jar_approvals", "cycle_id,member_key"), ("jar_notes", "id"),
    ("library_items", "id"), ("library_ratings", "item_id,member_key"),
    ("places", "id"), ("place_ratings", "place_id,member_key"),
    ("mood_entries", "day,member_key"), ("mood_analyses", "id"),
]


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    folder = Path(sys.argv[1])
    dry = "--dry-run" in sys.argv
    rows, photos = build(folder)

    print("Taşınacak:")
    for table, _ in ORDER:
        print(f"  {table:16} {len(rows[table])}")
    print(f"  profil fotoğrafı {len(photos)}")
    if dry:
        return

    key = service_key()
    h = {"apikey": key, "Authorization": f"Bearer {key}", "Content-Type": "application/json"}

    # Profil fotoğrafları → Drive (sadece henüz yüklenmemişse).
    _, existing = http("GET", f"{SUPABASE_URL}/rest/v1/members?select=key,photo_drive_id", h)
    have = {m["key"]: m.get("photo_drive_id") for m in (existing or [])}
    bridge_url = (HOME / ".loveyaniask/drive-bridge-url").read_text(encoding="utf-8").strip()
    bridge_secret = (HOME / ".loveyaniask/drive-bridge-secret").read_text(encoding="utf-8").strip()
    for m in rows["members"]:
        if have.get(m["key"]):
            m["photo_drive_id"] = have[m["key"]]
        elif photos.get(m["key"]):
            req = urllib.request.Request(bridge_url, data=json.dumps({
                "secret": bridge_secret, "action": "upload", "folder": "profiles",
                "name": f"profil-{m['key']}.jpg", "mimeType": "image/jpeg", "data": photos[m["key"]],
            }).encode("utf-8"), headers={"Content-Type": "application/json"})
            res = json.loads(urllib.request.urlopen(req).read().decode("utf-8"))
            assert res.get("ok"), f"Drive yükleme: {res}"
            m["photo_drive_id"] = res["id"]
            print(f"  Drive <- profil-{m['key']}.jpg")

    failed = False
    for table, conflict in ORDER:
        data = rows[table]
        if not data:
            continue
        # Satırların anahtarları farklı olabilir (ör. bazılarında tarih yok):
        # columns = hepsinin birleşimi, eksik olan sütun DB varsayılanını alır.
        columns = sorted({k for r in data for k in r})
        status, body = http("POST", f"{SUPABASE_URL}/rest/v1/{table}?on_conflict={conflict}&columns={','.join(columns)}",
                            {**h, "Prefer": "resolution=merge-duplicates,missing=default,return=minimal"}, data)
        ok = status in (200, 201, 204)
        failed |= not ok
        print(f"  {table:16} {'OK' if ok else f'HATA {status}: {body}'}")

    print("Doğrulama (Supabase'deki satır sayısı / beklenen):")
    for table, _ in ORDER:
        req = urllib.request.Request(f"{SUPABASE_URL}/rest/v1/{table}?select=*", method="HEAD",
                                     headers={**h, "Prefer": "count=exact", "Range": "0-0"})
        with urllib.request.urlopen(req) as res:
            total = int(res.headers.get("Content-Range", "*/0").split("/")[-1])
        mark = "OK" if total >= len(rows[table]) else "EKSIK"
        failed |= mark == "EKSIK"
        print(f"  {mark} {table:16} {total} / {len(rows[table])}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
