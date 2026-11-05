import { useEffect, useState } from "react";
import { ShoppingBag } from "lucide-react";

const backendUrl = (
  import.meta.env.VITE_BACKEND_URL || (import.meta.env.DEV ? "http://localhost:8081" : "")
).replace(/\/+$/, "");

export function BackendConnectionGate() {
  const [connected, setConnected] = useState(false);
  const [configured, setConfigured] = useState(Boolean(backendUrl));

  useEffect(() => {
    let active = true;
    let retryTimer: ReturnType<typeof setTimeout> | undefined;

    const checkConnection = async () => {
      if (!backendUrl) {
        setConfigured(false);
        retryTimer = setTimeout(checkConnection, 2500);
        return;
      }

      setConfigured(true);
      const controller = new AbortController();
      const timeout = setTimeout(() => controller.abort(), 4000);

      try {
        const response = await fetch(`${backendUrl}/health`, {
          method: "GET",
          cache: "no-store",
          signal: controller.signal,
        });
        if (!response.ok) throw new Error(`Backend health returned ${response.status}`);
        const health: unknown = await response.json();
        if (
          !health ||
          typeof health !== "object" ||
          !("status" in health) ||
          health.status !== "ok"
        ) {
          throw new Error("Backend health response is invalid");
        }
        if (active) setConnected(true);
      } catch {
        if (active) {
          setConnected(false);
          retryTimer = setTimeout(checkConnection, 2500);
        }
      } finally {
        clearTimeout(timeout);
      }
    };

    void checkConnection();
    return () => {
      active = false;
      if (retryTimer) clearTimeout(retryTimer);
    };
  }, []);

  if (connected) return null;

  return (
    <div className="store-connection-gate" role="status" aria-live="polite" aria-busy="true">
      <div className="store-shutter" aria-hidden="true">
        <div className="store-shutter-panel store-shutter-panel-left" />
        <div className="store-shutter-panel store-shutter-panel-right" />
        <div className="store-shutter-content">
          <div className="store-bag-wrap">
            <ShoppingBag size={48} strokeWidth={1.4} />
            <span className="store-bag-dot" />
          </div>
          <p className="store-brand">JHAKKAS</p>
        </div>
      </div>
      <div className="store-connection-message">
        <span className="store-connection-indicator" />
        <p>{configured ? "Connecting to the store..." : "Store setup in progress..."}</p>
        <span>
          {configured
            ? "We are opening the doors. This page will load automatically."
            : "The store is waiting for its backend connection."}
        </span>
      </div>
    </div>
  );
}
