import { cert, getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { createClient } from "@supabase/supabase-js";

function getServiceAccount() {
  const serviceAccountJson = process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
  if (!serviceAccountJson) {
    throw new Error("Missing FIREBASE_SERVICE_ACCOUNT_JSON");
  }

  const parsed: unknown = JSON.parse(serviceAccountJson);
  if (
    typeof parsed !== "object" ||
    parsed === null ||
    !("project_id" in parsed) ||
    typeof parsed.project_id !== "string" ||
    !("client_email" in parsed) ||
    typeof parsed.client_email !== "string" ||
    !("private_key" in parsed) ||
    typeof parsed.private_key !== "string"
  ) {
    throw new Error("FIREBASE_SERVICE_ACCOUNT_JSON is invalid");
  }
  return {
    projectId: parsed.project_id,
    clientEmail: parsed.client_email,
    privateKey: parsed.private_key,
  };
}

export function getFirebaseAdminAuth() {
  const app =
    getApps().find((candidate) => candidate.name === "jhakkas-firebase-admin") ??
    initializeApp({ credential: cert(getServiceAccount()) }, "jhakkas-firebase-admin");
  return getAuth(app);
}

export function getSupabaseAdmin() {
  const url = process.env.SUPABASE_URL;
  const serviceRoleKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!url || !serviceRoleKey) {
    throw new Error("Firebase auth bridge requires SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY");
  }
  return createClient(url, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
}
