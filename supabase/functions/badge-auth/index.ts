// badge-auth: sign in on a shared ward device with a printed staff badge and
// a personal PIN, without closing whatever the device has open.
//
// See docs/shared-device-auth-design.md.
//
// Served by the local stack's edge runtime (`supabase start`); no deploy step.
// verify_jwt = false is set for it in supabase/config.toml.
//
// It has to be callable without a session (verify_jwt = false): a tablet on
// the idle-lock screen, or on the login screen after a hard sign-out, has no
// session to present. What stops abuse is that nothing here works without the
// badge's secret, and nothing past `resolve` works without the PIN:
//
//   resolve       badge secret           -> whose badge it is (name, role, photo)
//   authenticate  badge secret + PIN     -> a real Supabase session for that person
//
// The PIN check, lockout counters and rate limits live in SQL
// (badge_verify_pin) so they run in one transaction. This function adds the
// one thing SQL cannot do: mint a session. It does so the supported way -
// an admin magic-link token exchanged immediately for a session - so the
// result is an ordinary GoTrue session that set-user-active can revoke and
// that auth.uid() resolves in every RLS policy.
//
// The service_role key never leaves this function's environment.

import { createClient } from "jsr:@supabase/supabase-js@2";

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

// SQL status -> HTTP status. The client reads `error.code`, not the number.
const FAILURE_HTTP: Record<string, number> = {
  badge_unknown: 404,
  badge_revoked: 410,
  account_disabled: 403,
  pin_incorrect: 401,
  pin_not_set: 428,
  locked: 423,
  rate_limited: 429,
};

const BADGE_TOKEN_RE = /^[A-Za-z0-9_-]{20,128}$/;
const MANUAL_CODE_RE = /^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{8}$/;
const PIN_RE = /^\d{4,6}$/;

function jsonResponse(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

function failure(
  code: string,
  message: string,
  extra: Record<string, unknown> = {},
): Response {
  return jsonResponse(FAILURE_HTTP[code] ?? 400, {
    error: { code, message, ...extra },
  });
}

async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(value),
  );
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

type Credential = {
  tokenHash: string | null;
  badgeNo: string | null;
  codeHash: string | null;
};

/// `b427`, `B 0427` and `0427` all mean `B-0427`. Mirrors normalizeBadgeNo
/// in lib/data/models/staff_credentials.dart.
function normalizeBadgeNo(input: string): string | null {
  const cleaned = input.toUpperCase().replace(/[^A-Z0-9]/g, "");
  const digits = cleaned.startsWith("B") ? cleaned.slice(1) : cleaned;
  if (!/^\d{1,8}$/.test(digits)) return null;
  return `B-${digits.padStart(4, "0")}`;
}

/// Either the QR token, or the printed badge number plus backup code.
async function readCredential(body: Record<string, unknown>): Promise<Credential | null> {
  const token = body.badgeToken;
  if (typeof token === "string") {
    if (!BADGE_TOKEN_RE.test(token)) return null;
    return { tokenHash: await sha256Hex(token), badgeNo: null, codeHash: null };
  }

  const badgeNo = typeof body.badgeNo === "string"
    ? normalizeBadgeNo(body.badgeNo)
    : null;
  const code = typeof body.manualCode === "string"
    ? body.manualCode.toUpperCase().replace(/[^A-Z0-9]/g, "")
    : "";
  if (!badgeNo || !MANUAL_CODE_RE.test(code)) return null;
  return { tokenHash: null, badgeNo, codeHash: await sha256Hex(code) };
}

function readDeviceId(body: Record<string, unknown>): string {
  const raw = typeof body.deviceId === "string" ? body.deviceId : "";
  return raw.replace(/[^A-Za-z0-9_-]/g, "").slice(0, 64) || "unknown";
}

function describeFailure(status: string): string {
  switch (status) {
    case "badge_unknown":
      return "This badge is not recognised.";
    case "badge_revoked":
      return "This badge has been revoked. Ask an administrator for a new one.";
    case "account_disabled":
      return "This staff account is disabled.";
    case "pin_incorrect":
      return "Incorrect PIN.";
    case "pin_not_set":
      return "No PIN has been set for this badge yet.";
    case "locked":
      return "Too many incorrect PINs. This badge is temporarily locked.";
    case "rate_limited":
      return "Too many attempts. Wait a minute and try again.";
    default:
      return "Badge sign-in failed.";
  }
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") {
    return jsonResponse(405, {
      error: { code: "invalid-argument", message: "Use POST." },
    });
  }

  try {
    const body = (await req.json().catch(() => ({}))) as Record<string, unknown>;
    const action = body.action;
    if (action !== "resolve" && action !== "authenticate") {
      return jsonResponse(400, {
        error: {
          code: "invalid-argument",
          message: "action must be 'resolve' or 'authenticate'.",
        },
      });
    }

    const credential = await readCredential(body);
    if (!credential) {
      return failure("badge_unknown", describeFailure("badge_unknown"));
    }
    const deviceId = readDeviceId(body);

    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const admin = createClient(
      supabaseUrl,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
      { auth: { persistSession: false, autoRefreshToken: false } },
    );

    const credentialParams = {
      p_token_hash: credential.tokenHash,
      p_badge_no: credential.badgeNo,
      p_code_hash: credential.codeHash,
    };

    // ------------------------------------------------------------------
    // resolve: whose badge is this?
    // ------------------------------------------------------------------
    if (action === "resolve") {
      const { data, error } = await admin.rpc("badge_resolve", {
        ...credentialParams,
        p_device_id: deviceId,
      });
      if (error) {
        return jsonResponse(500, { error: { code: "internal", message: error.message } });
      }
      const status = data?.status as string | undefined;
      if (status !== "ok") {
        return failure(status ?? "badge_unknown", describeFailure(status ?? ""));
      }
      return jsonResponse(200, {
        userId: data.userId,
        badgeNo: data.badgeNo,
        name: data.name,
        role: data.role,
        roleName: data.roleName,
        photoUrl: data.photoUrl,
        hasPin: data.hasPin,
        pinLength: data.pinLength,
        mustChangePin: data.mustChangePin,
        lockedUntil: data.lockedUntil,
      });
    }

    // ------------------------------------------------------------------
    // authenticate: badge + PIN -> session
    // ------------------------------------------------------------------
    const pin = body.pin;
    if (typeof pin !== "string" || !PIN_RE.test(pin)) {
      return failure("pin_incorrect", describeFailure("pin_incorrect"));
    }

    const { data: verified, error: verifyError } = await admin.rpc(
      "badge_verify_pin",
      { ...credentialParams, p_pin: pin, p_device_id: deviceId },
    );
    if (verifyError) {
      return jsonResponse(500, {
        error: { code: "internal", message: verifyError.message },
      });
    }
    const status = verified?.status as string | undefined;
    if (status !== "ok") {
      return failure(status ?? "badge_unknown", describeFailure(status ?? ""), {
        attemptsLeft: verified?.attemptsLeft ?? null,
        lockedUntil: verified?.lockedUntil ?? null,
      });
    }

    const userId = verified.userId as string;
    const email = verified.email as string | null;
    if (!email) {
      return jsonResponse(500, {
        error: { code: "internal", message: "This staff account has no sign-in email." },
      });
    }

    // Mint the session. generateLink sends no email; the token is exchanged
    // straight away and never leaves this function.
    const { data: link, error: linkError } = await admin.auth.admin.generateLink({
      type: "magiclink",
      email,
    });
    const hashedToken = link?.properties?.hashed_token;
    if (linkError || !hashedToken) {
      return jsonResponse(500, {
        error: {
          code: "internal",
          message: `Could not start a session: ${linkError?.message ?? "no token"}`,
        },
      });
    }

    const exchanger = createClient(supabaseUrl, Deno.env.get("SUPABASE_ANON_KEY")!, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: otp, error: otpError } = await exchanger.auth.verifyOtp({
      token_hash: hashedToken,
      type: "magiclink",
    });
    const session = otp?.session;
    if (otpError || !session || otp.user?.id !== userId) {
      return jsonResponse(500, {
        error: {
          code: "internal",
          message: `Could not start a session: ${otpError?.message ?? "no session"}`,
        },
      });
    }

    // End the outgoing person's session on the server, not just on the
    // device. Done after the new session exists, so a failure here can never
    // leave the tablet signed in as nobody.
    let previousUserId: string | null = null;
    const previousToken = body.previousAccessToken;
    if (typeof previousToken === "string" && previousToken.length > 0) {
      const { data: prev } = await admin.auth.getUser(previousToken);
      previousUserId = prev?.user?.id ?? null;
      const { error: signOutError } = await admin.auth.admin.signOut(
        previousToken,
        "local",
      );
      if (signOutError) {
        console.warn(`badge-auth: previous session not revoked: ${signOutError.message}`);
      }
    }

    const { error: auditError } = await admin.rpc("badge_record_switch", {
      p_user_id: userId,
      p_previous_user_id: previousUserId,
      p_device_id: deviceId,
      p_badge_no: verified.badgeNo,
    });
    if (auditError) {
      console.warn(`badge-auth: switch not audited: ${auditError.message}`);
    }

    return jsonResponse(200, {
      accessToken: session.access_token,
      refreshToken: session.refresh_token,
      expiresIn: session.expires_in,
      userId,
      badgeNo: verified.badgeNo,
      mustChangePin: verified.mustChangePin === true,
    });
  } catch (e) {
    return jsonResponse(500, { error: { code: "internal", message: String(e) } });
  }
});
