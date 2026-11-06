import { createHash, createHmac, randomBytes, scrypt, timingSafeEqual } from "node:crypto";
import type { DecodedIdToken } from "firebase-admin/auth";
import { getFirebaseAdminAuth, getSupabaseAdmin } from "../lib/firebase-admin";

const scryptAsync = (password: string, salt: Buffer) =>
  new Promise<Buffer>((resolve, reject) => {
    scrypt(password, salt, 64, { N: 32768, r: 8, p: 1, maxmem: 64 * 1024 * 1024 }, (error, key) => {
      if (error) reject(error);
      else resolve(key as Buffer);
    });
  });

function jsonError(message: string, status: number) {
  return Response.json({ error: message }, { status });
}

async function readJson(request: Request): Promise<Record<string, unknown> | Response> {
  try {
    const body: unknown = await request.json();
    if (typeof body !== "object" || body === null || Array.isArray(body)) {
      return jsonError("Invalid request body", 400);
    }
    return body as Record<string, unknown>;
  } catch {
    return jsonError("Invalid JSON request body", 400);
  }
}

async function verifyBearer(request: Request): Promise<DecodedIdToken | Response> {
  const authorization = request.headers.get("authorization");
  if (!authorization?.startsWith("Bearer ")) return jsonError("Authentication required", 401);
  try {
    return await getFirebaseAdminAuth().verifyIdToken(authorization.slice(7), true);
  } catch (error) {
    console.warn("Firebase token verification failed", error);
    return jsonError("Firebase session is invalid or expired", 401);
  }
}

function signDatabaseToken(userId: string) {
  const secret = process.env.SUPABASE_JWT_SECRET;
  if (!secret) throw new Error("Missing SUPABASE_JWT_SECRET");
  const issuedAt = Math.floor(Date.now() / 1000);
  const expiresAt = issuedAt + 45 * 60;
  const encode = (value: object) => Buffer.from(JSON.stringify(value)).toString("base64url");
  const unsigned = `${encode({ alg: "HS256", typ: "JWT" })}.${encode({
    aud: "authenticated",
    role: "authenticated",
    sub: userId,
    iat: issuedAt,
    exp: expiresAt,
  })}`;
  const signature = createHmac("sha256", secret).update(unsigned).digest("base64url");
  return { token: `${unsigned}.${signature}`, expiresAt };
}

async function resolveSupabaseUserId(decoded: DecodedIdToken) {
  const supabase = getSupabaseAdmin();
  const email = decoded.email_verified ? (decoded.email?.toLowerCase() ?? null) : null;
  const phone = decoded.phone_number ?? null;
  const { data: userId, error } = await supabase.rpc("resolve_firebase_identity", {
    _firebase_uid: decoded.uid,
    _email: email,
    _phone: phone,
  });
  if (error || !userId) {
    console.error("Could not map Firebase user to a database identity", error);
    throw new Error("Could not link this Firebase account to the database.");
  }

  const { data: profile, error: profileError } = await supabase
    .from("profiles")
    .select("full_name,email,phone")
    .eq("user_id", userId)
    .maybeSingle();
  if (profileError) {
    console.error("Could not load Firebase user's profile", profileError);
    throw new Error("Could not load your account profile.");
  }

  if (!profile) {
    const { error: insertError } = await supabase.from("profiles").insert({
      user_id: userId,
      full_name: decoded.name ?? null,
      email,
      phone,
    });
    if (insertError) {
      console.error("Could not create Firebase user's profile", insertError);
      throw new Error("Could not initialize your account profile.");
    }
  } else {
    const updates = {
      ...(profile.full_name ? {} : decoded.name ? { full_name: decoded.name } : {}),
      ...(profile.email ? {} : email ? { email } : {}),
      ...(profile.phone ? {} : phone ? { phone } : {}),
    };
    if (Object.keys(updates).length > 0) {
      const { error: updateError } = await supabase
        .from("profiles")
        .update(updates)
        .eq("user_id", userId);
      if (updateError) {
        console.error("Could not update Firebase user's profile", updateError);
        throw new Error("Could not update your account profile.");
      }
    }
  }
  return userId;
}

function normalizePhone(value: unknown) {
  if (typeof value !== "string") return null;
  const phone = value.replace(/[\s()-]/g, "");
  return /^\+[1-9]\d{7,14}$/.test(phone) ? phone : null;
}

function isValidPassword(value: unknown): value is string {
  if (typeof value !== "string") return false;
  const length = [...value].length;
  return length >= 10 && length <= 128;
}

function hashValue(value: string) {
  return createHash("sha256").update(value).digest("hex");
}

export async function handleFirebaseSession(request: Request) {
  const decoded = await verifyBearer(request);
  if (decoded instanceof Response) return decoded;
  if (
    decoded.firebase?.sign_in_provider === "password" &&
    decoded.email &&
    !decoded.email_verified
  ) {
    return jsonError("Verify your email before using your account.", 403);
  }

  try {
    const userId = await resolveSupabaseUserId(decoded);
    const { token, expiresAt } = signDatabaseToken(userId);
    return Response.json({
      access_token: token,
      user_id: userId,
      expires_at: expiresAt,
    });
  } catch (error) {
    console.error("Firebase database session creation failed", error);
    return jsonError(
      error instanceof Error ? error.message : "Could not create a database session",
      503,
    );
  }
}

export async function handlePhonePasswordRegistration(request: Request) {
  const decoded = await verifyBearer(request);
  if (decoded instanceof Response) return decoded;
  const body = await readJson(request);
  if (body instanceof Response) return body;
  if (!isValidPassword(body.password)) {
    return jsonError("Password must be between 10 and 128 characters", 400);
  }
  if (
    decoded.firebase?.sign_in_provider !== "phone" ||
    !decoded.phone_number ||
    decoded.phone_number !== normalizePhone(decoded.phone_number)
  ) {
    return jsonError("Verify your phone number by SMS before setting a password", 403);
  }

  try {
    const salt = randomBytes(16);
    const passwordHash = await scryptAsync(body.password, salt);
    const { error } = await getSupabaseAdmin()
      .from("firebase_phone_passwords")
      .upsert(
        {
          firebase_uid: decoded.uid,
          phone: decoded.phone_number,
          password_salt: salt.toString("hex"),
          password_hash: passwordHash.toString("hex"),
        },
        { onConflict: "firebase_uid" },
      );
    if (error) {
      console.error("Could not save phone password credential", error);
      return jsonError("Could not save the phone account password", 503);
    }
    return Response.json({ status: "ok" });
  } catch (error) {
    console.error("Phone password registration failed", error);
    return jsonError("Could not finish setting up the phone account", 503);
  }
}

export async function handlePhonePasswordLogin(request: Request) {
  const body = await readJson(request);
  if (body instanceof Response) return body;
  const phone = normalizePhone(body.phone);
  if (!phone || !isValidPassword(body.password)) {
    return jsonError("Phone number or password is incorrect", 401);
  }

  try {
    const supabase = getSupabaseAdmin();
    const ipAddress = request.headers.get("fly-client-ip") ?? "local";
    const { data: allowed, error: limitError } = await supabase.rpc(
      "consume_firebase_phone_login_attempt",
      {
        _phone_hash: hashValue(phone),
        _ip_hash: hashValue(ipAddress),
      },
    );
    if (limitError) {
      console.error("Phone sign-in rate limit check failed", limitError);
      return jsonError("Phone sign-in is temporarily unavailable", 503);
    }
    if (!allowed) return jsonError("Too many attempts. Try again in 15 minutes.", 429);

    const { data: credential, error } = await supabase
      .from("firebase_phone_passwords")
      .select("firebase_uid,password_salt,password_hash")
      .eq("phone", phone)
      .maybeSingle();
    if (error) {
      console.error("Could not load phone sign-in credential", error);
      return jsonError("Phone sign-in is temporarily unavailable", 503);
    }

    const salt = credential ? Buffer.from(credential.password_salt, "hex") : Buffer.alloc(16);
    const expected = credential ? Buffer.from(credential.password_hash, "hex") : Buffer.alloc(64);
    const actual = await scryptAsync(body.password, salt);
    if (!credential || expected.length !== actual.length || !timingSafeEqual(expected, actual)) {
      return jsonError("Phone number or password is incorrect", 401);
    }

    const customToken = await getFirebaseAdminAuth().createCustomToken(credential.firebase_uid);
    return Response.json({ custom_token: customToken });
  } catch (error) {
    console.error("Phone password sign-in failed", error);
    return jsonError("Phone sign-in is temporarily unavailable", 503);
  }
}
