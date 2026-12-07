// send-push — partnere anında APNs bildirimi gönderir.
//
// Uygulama, giriş yapmış kullanıcının oturumuyla çağırır:
//   POST /functions/v1/send-push
//   { "targetKey": "sevval", "title": "...", "body": "...", "dedupeKey": "mood.orhun",
//     "link": "library/<uuid>" }   ← isteğe bağlı: dokununca açılacak ekran
//
// Akış: çağıranın iki üyeden biri olduğu doğrulanır → aynı dedupeKey son
// DEDUPE_SECONDS içinde gönderildiyse atlanır → hedefin bütün cihaz
// token'larına APNs ile gönderilir → geçersiz token'lar silinir.
//
// Gizli değerler (supabase secrets set ile, repoda YOK):
//   APNS_KEY_P8     .p8 dosyasının tam içeriği
//   APNS_KEY_ID     10 karakterlik Key ID
//   APNS_TEAM_ID    Apple Team ID
//   APNS_BUNDLE_ID  uygulamanın bundle id'si (apns-topic)
//   APNS_HOST       (isteğe bağlı) varsayılan api.push.apple.com — TestFlight/App Store

import { createClient } from "npm:@supabase/supabase-js@2";

const DEDUPE_SECONDS = 600;

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const APNS_KEY_P8 = Deno.env.get("APNS_KEY_P8") ?? "";
const APNS_KEY_ID = Deno.env.get("APNS_KEY_ID") ?? "";
const APNS_TEAM_ID = Deno.env.get("APNS_TEAM_ID") ?? "";
const APNS_BUNDLE_ID = Deno.env.get("APNS_BUNDLE_ID") ?? "";
const APNS_HOST = Deno.env.get("APNS_HOST") ?? "api.push.apple.com";

const MEMBER_KEYS = new Set(["orhun", "sevval"]);
const LINK_PATTERN = /^(library|place|food)\/[0-9a-fA-F-]{36}$/;

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

// ---------------------------------------------------------------------------
// APNs JWT (ES256). Apple: en az 20 dk, en fazla 60 dk'da bir yenile.
// ---------------------------------------------------------------------------

let cachedJwt: { token: string; issuedAt: number } | null = null;
let cachedKey: CryptoKey | null = null;

function base64url(bytes: Uint8Array): string {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function signingKey(): Promise<CryptoKey> {
  if (cachedKey) return cachedKey;
  const pem = APNS_KEY_P8
    .replace(/-----BEGIN PRIVATE KEY-----/, "")
    .replace(/-----END PRIVATE KEY-----/, "")
    .replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  cachedKey = await crypto.subtle.importKey(
    "pkcs8",
    der,
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );
  return cachedKey;
}

async function apnsJwt(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedJwt && now - cachedJwt.issuedAt < 40 * 60) return cachedJwt.token;

  const enc = new TextEncoder();
  const header = base64url(enc.encode(JSON.stringify({ alg: "ES256", kid: APNS_KEY_ID })));
  const claims = base64url(enc.encode(JSON.stringify({ iss: APNS_TEAM_ID, iat: now })));
  const input = `${header}.${claims}`;
  // WebCrypto ECDSA imzası zaten JWT'nin istediği ham r||s (64 bayt) biçiminde.
  const sig = new Uint8Array(
    await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, await signingKey(), enc.encode(input)),
  );
  const token = `${input}.${base64url(sig)}`;
  cachedJwt = { token, issuedAt: now };
  return token;
}

async function sendToDevice(
  deviceToken: string,
  title: string,
  body: string,
  link?: string,
): Promise<{ ok: boolean; status: number; reason?: string }> {
  const res = await fetch(`https://${APNS_HOST}/3/device/${deviceToken}`, {
    method: "POST",
    headers: {
      authorization: `bearer ${await apnsJwt()}`,
      "apns-topic": APNS_BUNDLE_ID,
      "apns-push-type": "alert",
      "apns-priority": "10",
      "content-type": "application/json",
    },
    body: JSON.stringify({
      aps: { alert: { title, body }, sound: "default" },
      ...(link ? { link } : {}),
    }),
  });
  if (res.ok) {
    await res.body?.cancel();
    return { ok: true, status: res.status };
  }
  let reason: string | undefined;
  try {
    reason = (await res.json()).reason;
  } catch {
    reason = undefined;
  }
  return { ok: false, status: res.status, reason };
}

// ---------------------------------------------------------------------------

Deno.serve(async (req) => {
  if (req.method !== "POST") return json(405, { error: "method" });
  if (!APNS_KEY_P8 || !APNS_KEY_ID || !APNS_TEAM_ID || !APNS_BUNDLE_ID) {
    return json(500, { error: "apns_not_configured" });
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  if (!authHeader.startsWith("Bearer ")) return json(401, { error: "auth" });

  let payload: { targetKey?: string; title?: string; body?: string; dedupeKey?: string; link?: string };
  try {
    payload = await req.json();
  } catch {
    return json(400, { error: "json" });
  }
  const { targetKey, title, body, dedupeKey, link } = payload;
  if (
    typeof targetKey !== "string" || !MEMBER_KEYS.has(targetKey) ||
    typeof title !== "string" || title.length === 0 || title.length > 200 ||
    typeof body !== "string" || body.length > 1000 ||
    typeof dedupeKey !== "string" || dedupeKey.length === 0 || dedupeKey.length > 200 ||
    (link !== undefined && (typeof link !== "string" || !LINK_PATTERN.test(link)))
  ) {
    return json(400, { error: "params" });
  }

  // Çağıran gerçekten iki üyeden biri mi? (kendi oturumuyla, RLS'li)
  const asCaller = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false },
  });
  const { data: callerKey, error: callerErr } = await asCaller.rpc("current_member_key");
  if (callerErr || typeof callerKey !== "string") return json(403, { error: "not_member" });

  const admin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
    auth: { persistSession: false },
  });

  // Tekrar engeli.
  const { data: last } = await admin
    .from("push_log")
    .select("last_sent_at")
    .eq("dedupe_key", dedupeKey)
    .maybeSingle();
  if (last && Date.now() - new Date(last.last_sent_at).getTime() < DEDUPE_SECONDS * 1000) {
    return json(200, { skipped: "dedupe" });
  }
  await admin
    .from("push_log")
    .upsert({ dedupe_key: dedupeKey, last_sent_at: new Date().toISOString() });

  const { data: tokens, error: tokErr } = await admin
    .from("push_tokens")
    .select("apns_token")
    .eq("member_key", targetKey);
  if (tokErr) return json(500, { error: "tokens" });
  if (!tokens || tokens.length === 0) return json(200, { sent: 0, devices: 0 });

  const results = await Promise.all(
    tokens.map(async ({ apns_token }) => ({ apns_token, ...(await sendToDevice(apns_token, title, body, link)) })),
  );

  // Artık geçerli olmayan token'ları temizle.
  const dead = results
    .filter((r) => r.status === 410 || r.reason === "BadDeviceToken" || r.reason === "Unregistered")
    .map((r) => r.apns_token);
  if (dead.length > 0) await admin.from("push_tokens").delete().in("apns_token", dead);

  return json(200, {
    sent: results.filter((r) => r.ok).length,
    devices: results.length,
    failures: results.filter((r) => !r.ok).map((r) => ({ status: r.status, reason: r.reason })),
  });
});
