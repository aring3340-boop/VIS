import { preflight, reply, service } from "../_shared/http.ts";
import { normalizeCertificateCode } from "./certificate-code.mjs";
const maxRequestBodyBytes = 256;

Deno.serve(async (request) => {
  const options = preflight(request);
  if (options) return options;
  if (request.method !== "POST") return reply({ error: "Method not allowed." }, 405);

  try {
    const contentType = request.headers.get("content-type")?.split(";", 1)[0].trim().toLowerCase();
    if (contentType !== "application/json") return reply({ error: "Unsupported content type." }, 415);
    const contentLength = request.headers.get("content-length");
    if (contentLength && /^\d+$/.test(contentLength) && Number(contentLength) > maxRequestBodyBytes) {
      return reply({ error: "Request body is too large." }, 413);
    }

    const reader = request.body?.getReader();
    if (!reader) return reply({ error: "Invalid request." }, 400);
    const chunks: Uint8Array[] = [];
    let bodyLength = 0;
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      bodyLength += value.byteLength;
      if (bodyLength > maxRequestBodyBytes) {
        await reader.cancel();
        return reply({ error: "Request body is too large." }, 413);
      }
      chunks.push(value);
    }
    const bodyBytes = new Uint8Array(bodyLength);
    let offset = 0;
    for (const chunk of chunks) {
      bodyBytes.set(chunk, offset);
      offset += chunk.byteLength;
    }

    let body: unknown;
    try {
      body = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bodyBytes));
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
    const code = normalizeCertificateCode(codeValue);
    if (!code) return reply({ valid: false });

    const { data: allowed, error: limitError } = await service.rpc(
      "vis_reserve_certificate_lookup",
      {},
    );
    if (limitError) throw limitError;
    if (!allowed) return reply({ error: "Too many verification attempts." }, 429);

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
