export type MetaPixelEvent =
  | "PageView"
  | "ViewContent"
  | "AddToCart"
  | "InitiateCheckout"
  | "Purchase";

type MetaPixelData = Record<string, string | number | string[]>;
type MetaFbq = ((...args: unknown[]) => void) & {
  callMethod?: (...args: unknown[]) => void;
  queue: unknown[][];
  push: (...args: unknown[]) => void;
  loaded: boolean;
  version: string;
};

const pendingEvents: Array<{ event: MetaPixelEvent; data?: MetaPixelData }> = [];
let pixelActive = false;

declare global {
  interface Window {
    fbq?: MetaFbq;
    _fbq?: MetaFbq;
  }
}

export const META_PIXEL_CONSENT_KEY = "jhakkas_meta_pixel_consent";

export function setMetaPixelActive(active: boolean) {
  pixelActive = active;
  if (!active) pendingEvents.length = 0;
}

export function hasMetaPixelConsent() {
  return (
    typeof window !== "undefined" &&
    window.localStorage.getItem(META_PIXEL_CONSENT_KEY) === "granted"
  );
}

export function trackMetaEvent(event: MetaPixelEvent, data?: MetaPixelData) {
  if (!hasMetaPixelConsent()) return;

  if (!pixelActive || !window.fbq) {
    pendingEvents.push({ event, data });
    return;
  }
  if (data) window.fbq("track", event, data);
  else window.fbq("track", event);
}

export function setMetaPixelConsent(consent: "granted" | "denied") {
  window.localStorage.setItem(META_PIXEL_CONSENT_KEY, consent);
  if (consent === "granted") {
    window.fbq?.("consent", "grant");
  } else {
    setMetaPixelActive(false);
    window.fbq?.("consent", "revoke");
    for (const cookie of ["_fbp", "_fbc"]) {
      document.cookie = `${cookie}=; Max-Age=0; path=/; SameSite=Lax`;
    }
  }
  window.dispatchEvent(new Event("meta-pixel-consent-change"));
}

export function initializeMetaPixel(pixelId: string) {
  if (typeof window === "undefined" || !/^\d+$/.test(pixelId)) return;

  if (!window.fbq) {
    const fbq = function (...args: unknown[]) {
      if (fbq.callMethod) fbq.callMethod(...args);
      else fbq.queue.push(args);
    } as MetaFbq;
    fbq.queue = [];
    fbq.loaded = true;
    fbq.version = "2.0";
    fbq.push = fbq;
    window.fbq = fbq;
    window._fbq = fbq;

    const script = document.createElement("script");
    script.async = true;
    script.src = "https://connect.facebook.net/en_US/fbevents.js";
    document.head.appendChild(script);
  }

  window.fbq("init", pixelId);
  while (pendingEvents.length > 0) {
    const pending = pendingEvents.shift();
    if (!pending) continue;
    if (pending.data) window.fbq("track", pending.event, pending.data);
    else window.fbq("track", pending.event);
  }
}
