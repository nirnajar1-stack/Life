import { createClient, type SupabaseClient, type User } from "npm:@supabase/supabase-js@2";

export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

export function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

export function readBearer(req: Request): string | null {
  const header = req.headers.get("Authorization") ?? "";
  if (!header.startsWith("Bearer ")) return null;
  const token = header.slice("Bearer ".length).trim();
  return token.length > 0 ? token : null;
}

export async function verifyRequestUser(req: Request): Promise<User | null> {
  const token = readBearer(req);
  if (!token) return null;

  const url = Deno.env.get("SUPABASE_URL") ?? "";
  const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const authClient = createClient(url, anon, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data, error } = await authClient.auth.getUser(token);
  if (error || !data.user) return null;
  return data.user;
}

export function serviceClient(): SupabaseClient {
  const url = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceRole = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  return createClient(url, serviceRole, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

export function bodyHasUserId(body: Record<string, unknown>): boolean {
  return Object.prototype.hasOwnProperty.call(body, "user_id") ||
    Object.prototype.hasOwnProperty.call(body, "userId");
}

export async function readJson(req: Request): Promise<Record<string, unknown>> {
  const body = await req.json();
  if (body == null || typeof body !== "object" || Array.isArray(body)) {
    throw new Error("invalid_json");
  }
  return body as Record<string, unknown>;
}

export async function callHealthRpc<T>(
  client: SupabaseClient,
  fn: string,
  args: Record<string, unknown>,
): Promise<T> {
  const { data, error } = await client.rpc(fn, args);
  if (error) {
    throw new Error(error.message);
  }
  return data as T;
}

export function mapPrivateError(message: string): { status: number; error: string } {
  if (message.includes("draft not found") || message.includes("food item not found") ||
    message.includes("package not found") || message.includes("pattern not found") || message.includes("meal not found")) {
    return { status: 404, error: "not_found" };
  }
  if (message.includes("draft_not_open")) {
    return { status: 409, error: "draft_not_open" };
  }
  if (message.includes("package_link_conflict")) {
    return { status: 409, error: "package_link_conflict" };
  }
  return { status: 400, error: message };
}
