// Sets a staff account's active state, and — the part the client cannot do —
// revokes the account's auth sessions when it is deactivated.
//
// Why this exists: `profiles.is_active` is enforced by RLS on every read and
// write (see 20260904120000_fix_dynamic_rbac_enforcement.sql), so a deactivated
// account can no longer reach any data. But GoTrue validates access tokens
// statelessly, so the token itself stays valid until it expires and the app
// still looks logged in. Banning the auth user closes that: it blocks sign-in
// and refuses refresh, which caps the stale-token window at jwt_expiry
// (3600s in config.toml) instead of leaving the session alive indefinitely.
//
// Served by the local stack's edge runtime (`supabase start`); no deploy step.

import { createClient } from "jsr:@supabase/supabase-js@2";

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

// GoTrue has no "ban forever"; this is the conventional stand-in (~100 years).
const BAN_FOREVER = "876000h";
const UNBAN = "none";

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

    // Scoped to the caller's own JWT — used only to identify them and to run
    // the permission check as them. Never used for the privileged writes below.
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

    // Ask the database, not a hardcoded role id: has_permission() already
    // handles the admin bypass and refuses a deactivated caller.
    const { data: allowed, error: permError } = await callerClient.rpc(
      "has_permission",
      { p_perm: "manage_users" },
    );
    if (permError || allowed !== true) {
      return jsonResponse(403, {
        error: {
          code: "permission-denied",
          message: "Changing a staff account's status requires the manage_users permission.",
        },
      });
    }

    const body = await req.json().catch(() => ({}));
    const userId: unknown = body?.userId;
    const isActive: unknown = body?.isActive;
    if (typeof userId !== "string" || !userId || typeof isActive !== "boolean") {
      return jsonResponse(400, {
        error: {
          code: "invalid-argument",
          message: "userId (string) and isActive (boolean) are required.",
        },
      });
    }

    // Deactivating yourself would revoke your own session mid-request and is
    // never the intent.
    if (!isActive && userId === caller.id) {
      return jsonResponse(400, {
        error: {
          code: "invalid-argument",
          message: "You cannot deactivate your own account.",
        },
      });
    }

    // service_role — bypasses RLS. Required to write another user's profile
    // and to reach the auth admin API.
    const adminClient = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    const { data: target, error: targetError } = await adminClient
      .from("profiles")
      .select("id, role, is_active")
      .eq("id", userId)
      .maybeSingle();
    if (targetError || !target) {
      return jsonResponse(404, {
        error: { code: "not-found", message: "Staff profile not found." },
      });
    }

    // Do not let the facility lock itself out of its own administration.
    if (!isActive && target.role === "admin") {
      const { count, error: countError } = await adminClient
        .from("profiles")
        .select("id", { count: "exact", head: true })
        .eq("role", "admin")
        .eq("is_active", true);
      if (countError) {
        return jsonResponse(500, {
          error: { code: "internal", message: countError.message },
        });
      }
      if ((count ?? 0) <= 1) {
        return jsonResponse(409, {
          error: {
            code: "failed-precondition",
            message:
              "This is the last active administrator. Promote another admin before disabling this account.",
          },
        });
      }
    }

    const { error: updateError } = await adminClient
      .from("profiles")
      .update({ is_active: isActive })
      .eq("id", userId);
    if (updateError) {
      return jsonResponse(500, {
        error: { code: "internal", message: updateError.message },
      });
    }

    // Ban blocks sign-in and refuses refresh-token exchange. Unban restores it.
    const { error: banError } = await adminClient.auth.admin.updateUserById(
      userId,
      { ban_duration: isActive ? UNBAN : BAN_FOREVER },
    );
    if (banError) {
      // The profile flag is already written, so RLS is denying this account
      // either way — but the session was not revoked, and that must not pass
      // silently.
      return jsonResponse(500, {
        error: {
          code: "internal",
          message:
            `Account status saved, but revoking the session failed: ${banError.message}`,
        },
      });
    }

    return jsonResponse(200, { success: true, userId, isActive });
  } catch (e) {
    return jsonResponse(500, { error: { code: "internal", message: String(e) } });
  }
});
