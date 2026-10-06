// Phase 3: Supabase Edge Function port of functions/index.js's
// `createUserAccount` Firebase Cloud Function.
//
// Same trick, different runtime: lets an admin create a new staff account
// (a real Supabase Auth user + profiles row) without the admin's own
// Flutter session being affected, and without ever shipping the
// service_role key to the client — that key only exists in this function's
// environment (SUPABASE_SERVICE_ROLE_KEY, set automatically by Supabase for
// every Edge Function; never pass it through request bodies or logs).
//
// Served by the local stack's edge runtime (`supabase start`); no deploy step.
//
// Improvement over the original: if the profiles insert fails after the
// auth user was created, this rolls the auth user back — the Firebase
// version had no such rollback, so a Firestore write failure there could
// silently leave a real, working Firebase Auth account with no profile at
// all (that user could log in but the app would show them as generic
// "Medical Staff"/nurse via the fallback-profile path).

import { createClient } from "jsr:@supabase/supabase-js@2";

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

function jsonResponse(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }

  try {
    const authHeader = req.headers.get("Authorization");
    if (!authHeader) {
      return jsonResponse(401, {
        error: {
          code: "unauthenticated",
          message: "Request must be authenticated to invoke this function.",
        },
      });
    }

    // Scoped to the caller's own JWT — used only to identify who's calling
    // and read their role via RLS (profiles_select allows any authenticated
    // read). Never used for the privileged writes below.
    const callerClient = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_ANON_KEY")!,
      { global: { headers: { Authorization: authHeader } } },
    );

    const {
      data: { user: caller },
      error: callerError,
    } = await callerClient.auth.getUser();
    if (callerError || !caller) {
      return jsonResponse(401, {
        error: { code: "unauthenticated", message: "Invalid or expired session." },
      });
    }

    const { data: callerProfile } = await callerClient
      .from("profiles")
      .select("name")
      .eq("id", caller.id)
      .maybeSingle();

    // Ask the database rather than comparing against a hardcoded role id:
    // roles are dynamic now, has_permission() handles the admin bypass, and it
    // refuses a caller whose own account has been deactivated.
    const { data: allowed, error: permError } = await callerClient.rpc(
      "has_permission",
      { p_perm: "manage_users" },
    );
    if (permError || allowed !== true) {
      return jsonResponse(403, {
        error: {
          code: "permission-denied",
          message: "Creating staff accounts requires the manage_users permission.",
        },
      });
    }

    const body = await req.json().catch(() => ({}));
    const { email, password, name, role, isActive } = body ?? {};
    if (!email || !password || !name || !role) {
      return jsonResponse(400, {
        error: {
          code: "invalid-argument",
          message: "Email, password, name, and role are required.",
        },
      });
    }

    // service_role — bypasses RLS. The only client capable of creating an
    // auth user or writing a profile row as someone other than yourself.
    const adminClient = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    const { data: created, error: createError } = await adminClient.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      user_metadata: { name },
    });
    if (createError || !created.user) {
      return jsonResponse(500, {
        error: {
          code: "internal",
          message: createError?.message ?? "Failed to create user account",
        },
      });
    }

    const callerName =
      (callerProfile as { name?: string })?.name ||
      (caller.user_metadata?.name as string) ||
      "Administrator";

    // The first entry on the trail is written here, never taken from the
    // request: a caller could otherwise put any actor, time or reason on it.
    const initialHistory = [
      {
        eventId: `audit_${Date.now()}`,
        timestamp: new Date().toISOString(),
        userId: caller.id,
        userName: callerName,
        action: "create",
        reason: "Staff user account created",
      },
    ];

    const profile = {
      id: created.user.id,
      name,
      email,
      role,
      is_active: isActive !== false,
      created_at: new Date().toISOString(),
      history: initialHistory,
    };

    const { error: profileError } = await adminClient.from("profiles").insert(profile);
    if (profileError) {
      await adminClient.auth.admin.deleteUser(created.user.id);
      return jsonResponse(500, {
        error: { code: "internal", message: profileError.message },
      });
    }

    return jsonResponse(200, {
      success: true,
      user: {
        uid: profile.id,
        name: profile.name,
        email: profile.email,
        role: profile.role,
        isActive: profile.is_active,
        createdAt: profile.created_at,
        history: profile.history,
      },
    });
  } catch (e) {
    return jsonResponse(500, { error: { code: "internal", message: String(e) } });
  }
});
