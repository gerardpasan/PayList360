// PayList360 · Avisos al móvil de quien organiza (Web Push). La llama la base de datos al apuntarse un pago o una contestación.
// Las claves VAPID se generan aquí la primera vez y se guardan en pl360_cfg: la privada nunca sale del servidor.
import { b64u, peticion } from "./webpush.ts";
const URL_ = Deno.env.get("SUPABASE_URL")!, SR = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
async function rpc(fn: string, args: unknown) {
  const r = await fetch(`${URL_}/rest/v1/rpc/${fn}`, { method: "POST", headers: { apikey: SR, Authorization: "Bearer " + SR, "Content-Type": "application/json" }, body: JSON.stringify(args) });
  const t = await r.text(); if (!r.ok) throw new Error(`${fn} ${r.status} ${t}`); return t ? JSON.parse(t) : null;
}
const permitido = (u: string) => { try { const x = new URL(u), h = x.hostname.toLowerCase(); return x.protocol === "https:" && (["fcm.googleapis.com", "updates.push.services.mozilla.com", "web.push.apple.com"].includes(h) || h.endsWith(".push.services.mozilla.com") || h.endsWith(".push.apple.com") || h.endsWith(".notify.windows.com")); } catch { return false; } };
type Aviso = { endpoint: string; p256dh: string; auth: string; title: string; body: string };
const json = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: { "Content-Type": "application/json" } });
Deno.serve(async (req) => {
  if (req.method !== "POST") return json({}, 405);
  try {
    const clave = (await req.json().catch(() => null))?.clave;
    if (typeof clave !== "string" || !/^[0-9a-f]{64}$/.test(clave)) return json({ error: "no autorizado" }, 401);
    let v = await rpc("pl360_int_vapid", { p_tarea: clave, p_v: null });
    if (!v) {
      const kp = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
      v = await rpc("pl360_int_vapid", { p_tarea: clave, p_v: { pub: b64u(new Uint8Array(await crypto.subtle.exportKey("raw", kp.publicKey))), jwk: await crypto.subtle.exportKey("jwk", kp.privateKey) } });
    }
    const l: Aviso[] = await rpc("pl360_int_avisos", { p_tarea: clave }), fuera: string[] = [];
    let ok = 0, fallos = 0;
    await Promise.all(l.map(async (a) => {
      try {
        if (!permitido(a.endpoint)) { fuera.push(a.endpoint); return; }
        const { url, init } = await peticion(a, { title: a.title, body: a.body }, v, "https://appsis360.com", 86400, "high");
        const r = await fetch(url, init as RequestInit);
        if (r.status === 404 || r.status === 410) fuera.push(a.endpoint);
        if (r.ok) ok++; else { fallos++; console.log("push", r.status); }
      } catch (e) { fallos++; console.log("push", (e as Error).message); }
    }));
    if (fuera.length) await rpc("pl360_int_caducadas", { p_tarea: clave, p_eps: fuera });
    return json({ enviados: ok, fallos, caducadas: fuera.length });
  } catch (e) {
    const no = String(e).includes("no autorizado"); if (!no) console.error(String(e));
    return json({ error: no ? "no autorizado" : "error" }, no ? 401 : 500);
  }
});
