import * as React from "react";
import { render } from "@react-email/components";
import { parseEmailWebhookPayload } from "@lovable.dev/email-js";
import { WebhookError, verifyWebhookRequest } from "@lovable.dev/webhooks-js";
import { createClient } from "@supabase/supabase-js";
import type { Database } from "../../src/integrations/supabase/types";
import { SignupEmail } from "../../src/lib/email-templates/signup";
import { InviteEmail } from "../../src/lib/email-templates/invite";
import { MagicLinkEmail } from "../../src/lib/email-templates/magic-link";
import { RecoveryEmail } from "../../src/lib/email-templates/recovery";
import { EmailChangeEmail } from "../../src/lib/email-templates/email-change";
import { ReauthenticationEmail } from "../../src/lib/email-templates/reauthentication";

const EMAIL_SUBJECTS: Record<string, string> = {
  signup: "Confirm your email",
  invite: "You've been invited",
  magiclink: "Your login link",
  recovery: "Reset your password",
  email_change: "Confirm your new email",
  reauthentication: "Your verification code",
};

// Template mapping
const EMAIL_TEMPLATES: Record<string, React.ElementType> = {
  signup: SignupEmail,
  invite: InviteEmail,
  magiclink: MagicLinkEmail,
  recovery: RecoveryEmail,
  email_change: EmailChangeEmail,
  reauthentication: ReauthenticationEmail,
};

// Configuration
const SITE_NAME = "jhakkasbrand";
const SENDER_DOMAIN = "notify.jhakkasbd.com";
const ROOT_DOMAIN = "jhakkasbd.com";
const FROM_DOMAIN = "notify.jhakkasbd.com";

function redactEmail(email: string | null | undefined): string {
  if (!email) return "***";
  const [localPart, domain] = email.split("@");
  if (!localPart || !domain) return "***";
  return `${localPart[0]}***@${domain}`;
}

export const handleAuthWebhook = async (request: Request): Promise<Response> => {
  const apiKey = process.env.LOVABLE_API_KEY;

  if (!apiKey) {
    console.error("LOVABLE_API_KEY not configured");
    return Response.json({ error: "Server configuration error" }, { status: 500 });
  }

  // Verify signature + timestamp, then parse payload.
  let payload: Awaited<ReturnType<typeof parseEmailWebhookPayload>>;
  let run_id = "";
  try {
    const verified = await verifyWebhookRequest({
      req: request,
      secret: apiKey,
      parser: parseEmailWebhookPayload,
    });
    payload = verified.payload;
    if (typeof payload.run_id !== "string" || !payload.run_id || !payload.data) {
      return Response.json({ error: "Invalid webhook payload" }, { status: 400 });
    }
    run_id = payload.run_id;
  } catch (error) {
    if (error instanceof WebhookError) {
      switch (error.code) {
        case "invalid_signature":
        case "missing_timestamp":
        case "invalid_timestamp":
        case "stale_timestamp":
          console.error("Invalid webhook signature", { error: error.message });
          return Response.json({ error: "Invalid signature" }, { status: 401 });
        case "invalid_payload":
        case "invalid_json":
          console.error("Invalid webhook payload", { error: error.message });
          return Response.json({ error: "Invalid webhook payload" }, { status: 400 });
      }
    }

    console.error("Webhook verification failed", { error });
    return Response.json({ error: "Invalid webhook payload" }, { status: 400 });
  }

  if (!run_id) {
    console.error("Webhook payload missing run_id");
    return Response.json({ error: "Invalid webhook payload" }, { status: 400 });
  }

  if (payload.version !== "1") {
    console.error("Unsupported payload version", { version: payload.version, run_id });
    return Response.json(
      { error: `Unsupported payload version: ${payload.version}` },
      { status: 400 },
    );
  }

  const data = payload.data;
  if (
    typeof data.action_type !== "string" ||
    typeof data.email !== "string" ||
    typeof data.url !== "string"
  ) {
    return Response.json({ error: "Invalid webhook payload" }, { status: 400 });
  }

  // The email action type is in payload.data.action_type (e.g., "signup", "recovery")
  // payload.type is the hook event type ("auth")
  const emailType = data.action_type;
  console.log("Received auth event", {
    emailType,
    email_redacted: redactEmail(data.email),
    run_id,
  });

  const EmailTemplate = EMAIL_TEMPLATES[emailType];
  if (!EmailTemplate) {
    console.error("Unknown email type", { emailType, run_id });
    return Response.json({ error: `Unknown email type: ${emailType}` }, { status: 400 });
  }

  // For recovery (password reset), build a branded URL that points
  // directly to the app's reset-password page with the token_hash, so
  // the link in the email starts with jhakkasbd.com instead of the
  // Supabase verify URL.
  let confirmationUrl = data.url;
  if (emailType === "recovery" && typeof data.token_hash === "string") {
    confirmationUrl = `https://${ROOT_DOMAIN}/reset-password?token_hash=${encodeURIComponent(data.token_hash)}&type=recovery`;
  }

  // Build template props from payload.data (HookData structure)
  const templateProps = {
    siteName: SITE_NAME,
    siteUrl: `https://${ROOT_DOMAIN}`,
    recipient: data.email,
    confirmationUrl,
    token: payload.data.token,
    email: data.email,
    oldEmail: data.old_email,
    newEmail: data.new_email,
  };

  // Render React Email to HTML and plain text
  const element = React.createElement(EmailTemplate, templateProps);
  const html = await render(element);
  const text = await render(element, { plainText: true });

  // Enqueue email for async processing by the dispatcher (process-email-queue).
  const supabaseUrl = process.env.SUPABASE_URL;
  const supabaseServiceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;

  if (!supabaseUrl || !supabaseServiceKey) {
    console.error("Missing Supabase environment variables");
    return Response.json({ error: "Server configuration error" }, { status: 500 });
  }

  const supabase = createClient<Database>(supabaseUrl, supabaseServiceKey);
  const messageId = crypto.randomUUID();

  // Log pending BEFORE enqueue so we have a record even if enqueue crashes
  await supabase.from("email_send_log").insert({
    message_id: messageId,
    template_name: emailType,
    recipient_email: data.email,
    status: "pending",
  });

  const { error: enqueueError } = await supabase.rpc("enqueue_email", {
    queue_name: "auth_emails",
    payload: {
      run_id,
      message_id: messageId,
      to: data.email,
      from: `${SITE_NAME} <noreply@${FROM_DOMAIN}>`,
      sender_domain: SENDER_DOMAIN,
      subject: EMAIL_SUBJECTS[emailType] || "Notification",
      html,
      text,
      purpose: "transactional",
      label: emailType,
      queued_at: new Date().toISOString(),
    },
  });

  if (enqueueError) {
    console.error("Failed to enqueue auth email", { error: enqueueError, run_id, emailType });
    await supabase.from("email_send_log").insert({
      message_id: messageId,
      template_name: emailType,
      recipient_email: data.email,
      status: "failed",
      error_message: "Failed to enqueue email",
    });
    return Response.json({ error: "Failed to enqueue email" }, { status: 500 });
  }

  console.log("Auth email enqueued", {
    emailType,
    email_redacted: redactEmail(data.email),
    run_id,
  });

  return Response.json({ success: true, queued: true });
};
