import * as React from "react";
import { render } from "@react-email/components";
import { SignupEmail } from "../../src/lib/email-templates/signup";
import { InviteEmail } from "../../src/lib/email-templates/invite";
import { MagicLinkEmail } from "../../src/lib/email-templates/magic-link";
import { RecoveryEmail } from "../../src/lib/email-templates/recovery";
import { EmailChangeEmail } from "../../src/lib/email-templates/email-change";
import { ReauthenticationEmail } from "../../src/lib/email-templates/reauthentication";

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
const ROOT_DOMAIN = "jhakkasbd.com";

// Sample data for preview mode ONLY (not used in actual email sending).
// URLs are baked in at scaffold time from the project's real data.
// The sample email uses a fixed placeholder (RFC 6761 .test TLD) so the Go backend
// can always find-and-replace it with the actual recipient when sending test emails,
// even if the project's domain has changed since the template was scaffolded.
const SAMPLE_PROJECT_URL = "https://jhakkasbrand.lovable.app";
const SAMPLE_EMAIL = "user@example.test";
const SAMPLE_DATA: Record<string, object> = {
  signup: {
    siteName: SITE_NAME,
    siteUrl: SAMPLE_PROJECT_URL,
    recipient: SAMPLE_EMAIL,
    confirmationUrl: SAMPLE_PROJECT_URL,
  },
  magiclink: {
    siteName: SITE_NAME,
    confirmationUrl: SAMPLE_PROJECT_URL,
  },
  recovery: {
    siteName: SITE_NAME,
    confirmationUrl: SAMPLE_PROJECT_URL,
  },
  invite: {
    siteName: SITE_NAME,
    siteUrl: SAMPLE_PROJECT_URL,
    confirmationUrl: SAMPLE_PROJECT_URL,
  },
  email_change: {
    siteName: SITE_NAME,
    oldEmail: SAMPLE_EMAIL,
    email: SAMPLE_EMAIL,
    newEmail: SAMPLE_EMAIL,
    confirmationUrl: SAMPLE_PROJECT_URL,
  },
  reauthentication: {
    token: "123456",
  },
};

export const handleAuthPreview = async (request: Request): Promise<Response> => {
  const apiKey = process.env.LOVABLE_API_KEY;

  if (!apiKey) {
    return Response.json({ error: "Server configuration error" }, { status: 500 });
  }

  // Verify the caller is authorized with LOVABLE_API_KEY
  const authHeader = request.headers.get("Authorization");
  if (!authHeader || authHeader !== `Bearer ${apiKey}`) {
    return Response.json({ error: "Unauthorized" }, { status: 401 });
  }

  let type: string;
  try {
    const body = await request.json();
    type = body.type;
  } catch {
    return Response.json({ error: "Invalid JSON in request body" }, { status: 400 });
  }

  const EmailTemplate = EMAIL_TEMPLATES[type];

  if (!EmailTemplate) {
    return Response.json({ error: `Unknown email type: ${type}` }, { status: 400 });
  }

  const sampleData = SAMPLE_DATA[type] || {};
  const html = await render(React.createElement(EmailTemplate, sampleData));

  return new Response(html, {
    status: 200,
    headers: { "Content-Type": "text/html; charset=utf-8" },
  });
};
