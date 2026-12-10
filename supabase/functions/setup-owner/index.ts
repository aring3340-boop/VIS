import { preflight, reply, service } from "../_shared/http.ts";

function secretsMatch(supplied: string, configured: string) {
  let difference = supplied.length ^ configured.length;
  for (let index = 0; index < 256; index++) {
    difference |= (supplied.charCodeAt(index) || 0) ^ (configured.charCodeAt(index) || 0);
  }
  return difference === 0;
}

Deno.serve(async (request) => {
  const options = preflight(request);
  if (options) return options;
  if (request.method !== "POST") return reply({ error: "Method not allowed." }, 405);
  try {
    let body: unknown;
    try {
      body = await request.json();
    } catch {
      return reply({ error: "Invalid request body." }, 400);
    }
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      return reply({ error: "Invalid request body." }, 400);
    }
    const fields = body as Record<string, unknown>;
    const configuredSecret = Deno.env.get("VIS_OWNER_SETUP_SECRET") || "";
    const suppliedSecret = typeof fields.setupSecret === "string" ? fields.setupSecret : "";
    if (configuredSecret.length < 32 || configuredSecret.length > 256) {
      return reply({ error: "Owner setup is not configured." }, 503);
    }
    if (suppliedSecret.length > 256 || !secretsMatch(suppliedSecret, configuredSecret)) {
      return reply({ error: "Owner setup is not authorized." }, 401);
    }

    const name = typeof fields.name === "string" ? fields.name.trim() : "";
    const email = typeof fields.email === "string" ? fields.email.trim().toLowerCase() : "";
    const password = typeof fields.password === "string" ? fields.password : "";
    if (!name || name.length > 100 || !/^\S+@\S+\.\S+$/.test(email)
      || email.length > 254 || password.length < 8 || password.length > 128) {
      return reply({ error: "Enter a name, valid email, and password with at least 8 characters." }, 400);
    }
    const { data, error } = await service.auth.admin.createUser({
      email, password, email_confirm: true, user_metadata: { name },
    });
    if (error) return reply({ error: "Could not create the owner account." }, 400);

    const { error: bootstrapError } = await service.rpc("vis_bootstrap_owner", {
      owner_id: data.user.id, owner_email: email, owner_name: name,
    });
    if (bootstrapError) {
      const { error: cleanupError } = await service.auth.admin.deleteUser(data.user.id);
      if (cleanupError) console.error("Could not remove the incomplete owner account.");
      return reply({ error: "Owner setup could not be completed." }, 409);
    }
    return reply({ uid: data.user.id });
  } catch {
    console.error("Owner setup failed.");
    return reply({ error: "Owner setup failed. Please try again." }, 500);
  }
});
