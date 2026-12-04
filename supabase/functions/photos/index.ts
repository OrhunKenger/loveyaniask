// photos — fotoğrafları Orhun'un Drive'ına koyar / geri okur / siler.
//
// Uygulama, giriş yapmış kullanıcının oturumuyla çağırır (POST, JSON):
//   { "action": "upload", "folder": "mood"|"places"|"profiles", "mimeType": "image/jpeg", "data": "<base64>" }
//       → { "id": "<driveFileId>" }
//   { "action": "get", "id": "<driveFileId>" }
//       → ham görüntü baytları (Content-Type: görüntü türü)
//   { "action": "delete", "id": "<driveFileId>" }
//       → { "ok": true }
//
// Drive'a erişim, Orhun'un hesabındaki Apps Script köprüsü üzerinden
// (supabase/drive-bridge/Code.gs). Köprü sadece Loveyaniask klasörlerine dokunur.
//
// Gizli değerler (supabase secrets, repoda YOK):
//   DRIVE_BRIDGE_URL     Apps Script web uygulaması /exec adresi
//   DRIVE_BRIDGE_SECRET  köprünün BRIDGE_SECRET değeri

import { createClient } from "npm:@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;
const BRIDGE_URL = Deno.env.get("DRIVE_BRIDGE_URL") ?? "";
const BRIDGE_SECRET = Deno.env.get("DRIVE_BRIDGE_SECRET") ?? "";

const FOLDERS = new Set(["mood", "places", "profiles"]);
const MIME_TYPES: Record<string, string> = {
  "image/jpeg": "jpg",
  "image/png": "png",
  "image/heic": "heic",
};
/** base64 uzunluğu üst sınırı (~10 MB görüntü). */
const MAX_BASE64 = 14_000_000;
const DRIVE_ID = /^[A-Za-z0-9_-]{10,200}$/;

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

async function bridge(payload: Record<string, unknown>): Promise<Record<string, unknown>> {
  // Apps Script POST'a 302 ile cevap verir; fetch yönlendirmeyi GET ile izler
  // ve sonucu oradan alır (beklenen davranış).
  const res = await fetch(BRIDGE_URL, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ ...payload, secret: BRIDGE_SECRET }),
    redirect: "follow",
  });
  const text = await res.text();
  try {
    return JSON.parse(text);
  } catch {
    return { ok: false, error: `bridge_${res.status}` };
  }
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json(405, { error: "method" });
  if (!BRIDGE_URL || !BRIDGE_SECRET) return json(500, { error: "bridge_not_configured" });

  const authHeader = req.headers.get("Authorization") ?? "";
  if (!authHeader.startsWith("Bearer ")) return json(401, { error: "auth" });

  // Çağıran iki üyeden biri mi?
  const asCaller = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false },
  });
  const { data: callerKey, error: callerErr } = await asCaller.rpc("current_member_key");
  if (callerErr || typeof callerKey !== "string") return json(403, { error: "not_member" });

  let p: Record<string, unknown>;
  try {
    p = await req.json();
  } catch {
    return json(400, { error: "json" });
  }

  switch (p.action) {
    case "upload": {
      const folder = p.folder;
      const mimeType = p.mimeType;
      const data = p.data;
      if (
        typeof folder !== "string" || !FOLDERS.has(folder) ||
        typeof mimeType !== "string" || !(mimeType in MIME_TYPES) ||
        typeof data !== "string" || data.length === 0 || data.length > MAX_BASE64
      ) {
        return json(400, { error: "params" });
      }
      const stamp = new Date().toISOString().replace(/[:.]/g, "-");
      const name = `${folder}-${stamp}-${callerKey}-${crypto.randomUUID().slice(0, 8)}.${MIME_TYPES[mimeType]}`;
      const r = await bridge({ action: "upload", folder, name, mimeType, data });
      if (r.ok !== true || typeof r.id !== "string") return json(502, { error: r.error ?? "upload" });
      return json(200, { id: r.id });
    }

    case "get": {
      if (typeof p.id !== "string" || !DRIVE_ID.test(p.id)) return json(400, { error: "params" });
      const r = await bridge({ action: "get", id: p.id });
      if (r.ok !== true || typeof r.data !== "string") {
        return json(r.error === "not_found" ? 404 : 502, { error: r.error ?? "get" });
      }
      const bytes = Uint8Array.from(atob(r.data), (c) => c.charCodeAt(0));
      return new Response(bytes, {
        status: 200,
        headers: {
          "Content-Type": typeof r.mimeType === "string" ? r.mimeType : "application/octet-stream",
          // Drive dosyası değişmez (yeni foto = yeni id) → cihaz uzun süre önbellekleyebilir.
          "Cache-Control": "private, max-age=31536000, immutable",
        },
      });
    }

    case "delete": {
      if (typeof p.id !== "string" || !DRIVE_ID.test(p.id)) return json(400, { error: "params" });
      const r = await bridge({ action: "delete", id: p.id });
      if (r.ok !== true) return json(r.error === "not_found" ? 404 : 502, { error: r.error ?? "delete" });
      return json(200, { ok: true });
    }

    default:
      return json(400, { error: "action" });
  }
});
