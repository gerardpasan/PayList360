// PayList360 · Justificantes. Sube, enseña y borra archivos del espacio privado.
// Comprueba la clave en la base de datos y que el archivo sea de verdad una imagen o un PDF.
const URL_ = Deno.env.get("SUPABASE_URL")!;
const SR = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const CUBO = "pl360-justificantes", MAX = 5 * 1024 * 1024, MAX_JSON = 7_100_000;
const MIME: Record<string, string> = { jpg: "image/jpeg", png: "image/png", webp: "image/webp", pdf: "application/pdf" };
const CORS = {
  "Access-Control-Allow-Origin": "https://paylist360.appsis360.com",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers": "content-type, apikey",
  "Vary": "Origin", "X-Content-Type-Options": "nosniff", "Cache-Control": "no-store",
};
const AUT = { apikey: SR, Authorization: "Bearer " + SR };
const json = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: { ...CORS, "Content-Type": "application/json" } });

class Aviso extends Error {}
async function rpc(fn: string, args: unknown) {
  const r = await fetch(`${URL_}/rest/v1/rpc/${fn}`, { method: "POST", headers: { ...AUT, "Content-Type": "application/json" }, body: JSON.stringify(args) });
  const t = await r.text(), d = t ? JSON.parse(t) : null;
  if (!r.ok) { if (d?.code === "P0001") throw new Aviso(d.message); throw new Error(fn + " " + r.status); }
  return d;
}
// Tipo según los primeros bytes; no se hace caso de lo que diga el móvil
function tipo(b: Uint8Array): string {
  const s = String.fromCharCode(...b.subarray(0, 12));
  if (b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return "jpg";
  if (s.startsWith("\x89PNG\r\n\x1a\n")) return "png";
  if (s.startsWith("RIFF") && s.slice(8, 12) === "WEBP") return "webp";
  if (s.startsWith("%PDF-")) return "pdf";
  return "";
}
async function leer(req: Request): Promise<string> {
  if (Number(req.headers.get("content-length") || 0) > MAX_JSON) throw new Aviso("El archivo supera los 5 MB.");
  const lector = req.body?.getReader(); if (!lector) return "";
  const partes: Uint8Array[] = []; let n = 0;
  for (;;) {
    const { done, value } = await lector.read(); if (done) break;
    n += value.length; if (n > MAX_JSON) { await lector.cancel(); throw new Aviso("El archivo supera los 5 MB."); }
    partes.push(value);
  }
  return new TextDecoder().decode(await new Blob(partes as BlobPart[]).arrayBuffer());
}
const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
  if (req.method !== "POST") return json({ error: "Método no permitido." }, 405);
  try {
    let q: Record<string, unknown>;
    try { q = JSON.parse(await leer(req)); } catch (e) { if (e instanceof Aviso) throw e; throw new Aviso("Datos no válidos."); }
    const accion = q?.accion, clave = q?.clave, pago = q?.pago;
    if (typeof clave !== "string" || clave.length > 100) throw new Aviso("Datos no válidos.");
    if (accion === "limpiar") {
      const paths = await rpc("pl360_int_cola", { p_tarea: clave }) as string[];
      if (paths.length) {
        const r = await fetch(`${URL_}/storage/v1/object/${CUBO}`, { method: "DELETE", headers: { ...AUT, "Content-Type": "application/json" }, body: JSON.stringify({ prefixes: paths }) });
        if (!r.ok) throw new Error("borrar " + r.status);
        await rpc("pl360_int_hecho", { p_paths: paths });
      }
      return json({ ok: true });
    }
    if (typeof pago !== "string" || !UUID.test(pago)) throw new Aviso("Datos no válidos.");
    if (accion === "subir") {
      if (typeof q.datos !== "string") throw new Aviso("Datos no válidos.");
      let b: Uint8Array<ArrayBuffer>;
      try { b = Uint8Array.from(atob(q.datos), (c) => c.charCodeAt(0)); } catch { throw new Aviso("Datos no válidos."); }
      const ext = tipo(b);
      if (!ext) throw new Aviso("El justificante tiene que ser una foto o un PDF.");
      if (b.length > MAX) throw new Aviso("El archivo supera los 5 MB.");
      const ip = req.headers.get("cf-connecting-ip") || (req.headers.get("x-forwarded-for") || "?").split(",")[0].trim();
      const path = await rpc("pl360_int_subir", { p_token: clave, p_pago: pago, p_bytes: b.length, p_ext: ext, p_ip: ip });
      const r = await fetch(`${URL_}/storage/v1/object/${CUBO}/${path}`, { method: "POST", headers: { ...AUT, "Content-Type": MIME[ext] }, body: b });
      if (!r.ok) { await rpc("pl360_int_fallo", { p_path: path }); throw new Error("subir " + r.status); }
      return json({ ok: true, j: ext });
    }
    if (accion === "ver") {
      const path = await rpc("pl360_int_ver", { p_clave: clave, p_pago: pago });
      if (!path) return json({ error: "Este justificante ya no está disponible." }, 404);
      const r = await fetch(`${URL_}/storage/v1/object/${CUBO}/${path}`, { headers: AUT });
      if (!r.ok) throw new Error("ver " + r.status);
      return new Response(r.body, { headers: { ...CORS, "Content-Type": MIME[path.split(".").pop()] || "application/octet-stream", "Content-Disposition": "attachment" } });
    }
    throw new Aviso("Datos no válidos.");
  } catch (e) {
    if (e instanceof Aviso) return json({ error: e.message === "NO_EXISTE" ? "Este enlace ya no funciona." : e.message }, 400);
    console.error((e as Error).message);
    return json({ error: "No se ha podido completar. Inténtalo de nuevo en un rato." }, 500);
  }
});
