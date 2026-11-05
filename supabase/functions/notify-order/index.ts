// Edge function: send order notification to Telegram
// SECURITY: Requires authenticated request (verify_jwt = true by default)
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

interface OrderItem {
  name: string;
  size?: string | null;
  color?: string | null;
  quantity: number;
  price: number;
}

interface OrderPayload {
  orderId: string;
  customerName: string;
  customerPhone: string;
  customerEmail?: string | null;
  address: {
    street?: string;
    city?: string;
    district?: string;
    division?: string;
    postcode?: string;
  };
  paymentMethod: string;
  notes?: string | null;
  subtotal: number;
  shippingFee: number;
  discountAmount: number;
  couponCode?: string | null;
  total: number;
  items: OrderItem[];
}

const fmt = (n: number) => `৳${n.toLocaleString()}`;
const escapeMarkdown = (s: string) => s.replace(/[_*`]/g, "\\$&").replaceAll("[", "\\[");
const display = (s?: string | null) => escapeMarkdown((s || "—").trim() || "—");

// Basic in-memory rate limit (per cold start instance — best-effort)
const recent = new Map<string, number>();
const RATE_WINDOW_MS = 10_000;

function validate(payload: unknown): OrderPayload {
  if (!payload || typeof payload !== "object") throw new Error("invalid_payload");
  const p = payload as Record<string, unknown>;
  if (typeof p.orderId !== "string" || p.orderId.length < 4 || p.orderId.length > 100)
    throw new Error("invalid_orderId");
  if (
    typeof p.customerName !== "string" ||
    p.customerName.length < 1 ||
    p.customerName.length > 200
  )
    throw new Error("invalid_customerName");
  if (
    typeof p.customerPhone !== "string" ||
    p.customerPhone.length < 4 ||
    p.customerPhone.length > 50
  )
    throw new Error("invalid_customerPhone");
  if (!Array.isArray(p.items) || p.items.length === 0 || p.items.length > 100)
    throw new Error("invalid_items");
  return p as unknown as OrderPayload;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: corsHeaders });
  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "method_not_allowed" }), {
      status: 405,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  // Auth: require a valid bearer token (verify_jwt is on by default)
  const authHeader = req.headers.get("authorization") ?? "";
  if (!authHeader.toLowerCase().startsWith("bearer ")) {
    return new Response(JSON.stringify({ error: "unauthorized" }), {
      status: 401,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  let data: OrderPayload;
  try {
    const json = await req.json();
    data = validate(json);
  } catch (e) {
    return new Response(JSON.stringify({ error: "invalid_payload", detail: String(e) }), {
      status: 400,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  // Per-orderId dedupe / rate limit
  const now = Date.now();
  const last = recent.get(data.orderId);
  if (last && now - last < RATE_WINDOW_MS) {
    return new Response(JSON.stringify({ ok: true, deduped: true }), {
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
  recent.set(data.orderId, now);
  // prune
  if (recent.size > 500) {
    for (const [k, v] of recent) if (now - v > RATE_WINDOW_MS) recent.delete(k);
  }

  const TELEGRAM_BOT_TOKEN = Deno.env.get("TELEGRAM_BOT_TOKEN");
  const LOVABLE_API_KEY = Deno.env.get("LOVABLE_API_KEY");
  const TELEGRAM_API_KEY = Deno.env.get("TELEGRAM_API_KEY");
  const configuredChatId = Deno.env.get("TELEGRAM_CHAT_ID")?.trim();
  const CHAT_ID =
    configuredChatId === "-1003892383415" ? "-1003893283415" : configuredChatId || "-1003893283415";

  if (!CHAT_ID || (!TELEGRAM_BOT_TOKEN && (!LOVABLE_API_KEY || !TELEGRAM_API_KEY))) {
    return new Response(
      JSON.stringify({ ok: false, skipped: true, reason: "telegram_not_configured" }),
      {
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }

  const itemsText = data.items
    .map(
      (i) =>
        `• ${display(i.name)} (${display(i.size || "-")}/${display(i.color || "-")}) × ${i.quantity} — ${fmt(i.price * i.quantity)}`,
    )
    .join("\n");

  const addressText = [
    data.address.street,
    data.address.city,
    data.address.division || data.address.district,
    data.address.postcode,
  ]
    .filter((s) => s && s.trim())
    .map(display)
    .join(", ");

  const dateText = new Intl.DateTimeFormat("en-GB", {
    dateStyle: "medium",
    timeStyle: "short",
    timeZone: "Asia/Dhaka",
  }).format(new Date());

  const lines = [
    `🛒 *New Order Received!*`,
    ``,
    `📦 *Order ID:* ${display(data.orderId)}`,
    `👤 *Customer:* ${display(data.customerName)}`,
    `📞 *Phone:* ${display(data.customerPhone)}`,
    `📧 *Email:* ${display(data.customerEmail)}`,
    `💳 *Payment Method:* ${display(data.paymentMethod.toUpperCase())}`,
    ``,
    `📅 *Date:* ${display(dateText)}`,
    `📍 *Address:* ${addressText || "—"}`,
    `📝 *Notes:* ${display(data.notes)}`,
    ``,
    `🛍 *Items:*`,
    itemsText,
    ``,
    `🎟 *Coupon:* ${display(data.couponCode || "No coupon")}`,
    ``,
    `💰 *Order Summary:*`,
    `Subtotal: ${fmt(data.subtotal)}`,
    `Shipping: ${fmt(data.shippingFee)}`,
    `Discount: -${fmt(data.discountAmount)}`,
    `--------------------`,
    `✅ *Total:* ${fmt(data.total)}`,
  ]
    .filter(Boolean)
    .join("\n");

  const telegramPayload = { chat_id: CHAT_ID, text: lines, parse_mode: "Markdown" };
  const res = TELEGRAM_BOT_TOKEN
    ? await fetch(`https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(telegramPayload),
      })
    : await fetch(`https://connector-gateway.lovable.dev/telegram/sendMessage`, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${LOVABLE_API_KEY}`,
          "X-Connection-Api-Key": TELEGRAM_API_KEY,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(telegramPayload),
      });

  if (!res.ok) {
    const body = await res.text();
    console.error(`Telegram sendMessage failed [${res.status}]: ${body}`);
    return new Response(JSON.stringify({ ok: false, error: `telegram_${res.status}` }), {
      status: 502,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  return new Response(JSON.stringify({ ok: true }), {
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
});
