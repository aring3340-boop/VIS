import { preflight, reply, service } from "../_shared/http.ts";

const codePattern = /^VIS-(?:[A-Z0-9]{6}|[A-F0-9]{32})$/;
const encoder = new TextEncoder();

async function clientHash(request: Request) {
  const secret = Deno.env.get("VIS_CERTIFICATE_RATE_LIMIT_SECRET");
  const forwardedFor = request.headers.get("x-forwarded-for");
  const addresses = forwardedFor?.split(",").map(value => value.trim()).filter(Boolean) || [];
  const clientAddress = addresses[addresses.length - 1];
  if (!secret || encoder.encode(secret).length < 32 || !clientAddress || clientAddress.length > 100) {
    return null;
  }
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign("HMAC", key, encoder.encode(clientAddress));
  return Array.from(new Uint8Array(signature), byte => byte.toString(16).padStart(2, "0")).join("");
}

Deno.serve(async (request) => {
  const options = preflight(request);
  if (options) return options;
  if (request.method !== "POST") return reply({ error: "Method not allowed." }, 405);

  try {
    const targetClient = await clientHash(request);
    if (!targetClient) return reply({ error: "Certificate verification is not configured." }, 503);
    const { data: allowed, error: limitError } = await service.rpc(
      "vis_reserve_certificate_lookup",
      { target_client: targetClient },
    );
    if (limitError) throw limitError;
    if (!allowed) return reply({ error: "Too many verification attempts." }, 429);

    const contentType = request.headers.get("content-type")?.split(";", 1)[0].trim().toLowerCase();
    if (contentType !== "application/json") return reply({ error: "Unsupported content type." }, 415);
    const contentLength = request.headers.get("content-length");
    if (contentLength && /^\d+$/.test(contentLength) && Number(contentLength) > 256) {
      return reply({ error: "Request body is too large." }, 413);
    }
    const requestBody = await request.text();
    if (encoder.encode(requestBody).length > 256) return reply({ error: "Request body is too large." }, 413);

    let body: unknown;
    try {
      body = JSON.parse(requestBody);
    } catch {
      return reply({ error: "Invalid request." }, 400);
    }
    if (typeof body !== "object" || body === null || Array.isArray(body)) {
      return reply({ error: "Invalid request." }, 400);
    }
    const codeValue = (body as Record<string, unknown>).code;
    if (typeof codeValue !== "string" || codeValue.length > 36) {
      return reply({ error: "Invalid request." }, 400);
    }
    const code = codeValue.trim().toUpperCase();
    if (!codePattern.test(code)) return reply({ valid: false });

    const { data, error } = await service.from("app_records")
      .select("data")
      .eq("collection", "certificates")
      .filter("data->>code", "eq", code)
      .maybeSingle();
    if (error) throw error;
    if (!data || typeof data.data !== "object" || data.data === null || Array.isArray(data.data)) {
      return reply({ valid: false });
    }

    const record = data.data as Record<string, unknown>;
    return reply({
      valid: true,
      certificate: {
        code,
        studentName_en: typeof record.studentName_en === "string" ? record.studentName_en.slice(0, 120) : "",
        program: typeof record.program === "string" ? record.program.slice(0, 100) : "",
        date: typeof record.date === "string" && /^\d{4}-\d{2}-\d{2}$/.test(record.date) ? record.date : "",
      },
    });
  } catch {
    console.error("Certificate verification failed.");
    return reply({ error: "Certificate verification failed." }, 500);
  }
});
