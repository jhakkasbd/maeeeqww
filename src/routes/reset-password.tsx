import { createFileRoute, useNavigate, Link } from "@tanstack/react-router";
import { useEffect, useState } from "react";
import { Eye, EyeOff } from "lucide-react";
import { Navbar } from "@/components/Navbar";
import { Footer } from "@/components/Footer";
import { useAuth } from "@/hooks/use-auth";
import { supabase } from "@/integrations/supabase/client";

export const Route = createFileRoute("/reset-password")({
  head: () => ({
    meta: [
      { title: "Reset Password — Jhakkas" },
      { name: "description", content: "Set a new password for your Jhakkas account." },
    ],
  }),
  component: ResetPasswordPage,
});

function ResetPasswordPage() {
  const navigate = useNavigate();
  const { updatePassword } = useAuth();
  const [password, setPassword] = useState("");
  const [confirmPassword, setConfirmPassword] = useState("");
  const [showPassword, setShowPassword] = useState(false);
  const [error, setError] = useState("");
  const [linkExpired, setLinkExpired] = useState(false);
  const [verifying, setVerifying] = useState(true);
  const [loading, setLoading] = useState(false);

  useEffect(() => {
    if (typeof window === "undefined") return;
    (async () => {
      // Check for error in hash (Supabase puts errors in URL hash)
      const hash = window.location.hash.slice(1);
      if (hash) {
        const hashParams = new URLSearchParams(hash);
        const errCode = hashParams.get("error_code");
        const errDesc = hashParams.get("error_description");
        if (errCode || errDesc) {
          setLinkExpired(true);
          setError(
            errDesc?.replace(/\+/g, " ") || "This password reset link is invalid or has expired.",
          );
          setVerifying(false);
          return;
        }
      }

      // Verify token_hash from query params (custom branded link from email)
      const url = new URL(window.location.href);
      const tokenHash = url.searchParams.get("token_hash");
      const type = url.searchParams.get("type");
      if (tokenHash && type === "recovery") {
        const { error: verifyError } = await supabase.auth.verifyOtp({
          token_hash: tokenHash,
          type: "recovery",
        });
        if (verifyError) {
          setLinkExpired(true);
          setError("This password reset link is invalid or has expired.");
        }
        setVerifying(false);
        return;
      }

      // Otherwise check if user already has a recovery session
      const { data } = await supabase.auth.getSession();
      if (!data.session) {
        setLinkExpired(true);
        setError("No active reset session. Please request a new password reset link.");
      }
      setVerifying(false);
    })();
  }, []);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError("");
    if (password !== confirmPassword) {
      setError("Passwords do not match");
      return;
    }
    setLoading(true);
    try {
      await updatePassword(password);
      navigate({ to: "/account" });
    } catch (err: unknown) {
      setError(err instanceof Error ? err.message : "Something went wrong");
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="min-h-screen">
      <Navbar />
      <section className="pt-28 md:pt-32 pb-24 bg-cream">
        <div className="max-w-md mx-auto px-6">
          <div className="text-center mb-10">
            <p className="text-[10px] tracking-[0.3em] uppercase text-gold mb-4">Secure Account</p>
            <h1 className="font-serif text-3xl md:text-4xl text-foreground">Reset Password</h1>
            <div className="sep-line mt-6" />
          </div>

          <div className="bg-card p-8 md:p-10 border border-border shadow-[0_20px_60px_-30px_oklch(0_0_0/0.15)]">
            {error && (
              <div className="mb-5 p-3 bg-destructive/10 text-destructive text-sm text-center">
                {error}
              </div>
            )}
            {verifying ? (
              <div className="text-center py-8 text-sm text-muted-foreground">
                Verifying link...
              </div>
            ) : linkExpired ? (
              <div className="text-center space-y-5">
                <p className="text-sm text-muted-foreground">
                  Please request a new password reset link from the login page.
                </p>
                <Link
                  to="/login"
                  className="inline-block w-full py-4 bg-primary text-primary-foreground text-[10px] tracking-[0.25em] uppercase hover:bg-gold hover:text-primary transition-colors btn-glow"
                >
                  Go to Login
                </Link>
              </div>
            ) : (
              <form onSubmit={handleSubmit} className="space-y-4">
                {[
                  { label: "New Password", value: password, setter: setPassword },
                  { label: "Confirm Password", value: confirmPassword, setter: setConfirmPassword },
                ].map((field) => (
                  <div key={field.label}>
                    <label className="text-[10px] tracking-[0.25em] uppercase text-muted-foreground mb-2 block">
                      {field.label}
                    </label>
                    <div className="relative">
                      <input
                        type={showPassword ? "text" : "password"}
                        value={field.value}
                        onChange={(e) => field.setter(e.target.value)}
                        autoCapitalize="none"
                        autoCorrect="off"
                        spellCheck={false}
                        className="w-full px-4 py-3.5 pr-12 bg-transparent border border-border text-sm focus:outline-none focus:border-gold transition-colors"
                        placeholder="••••••••"
                        required
                        minLength={6}
                      />
                      <button
                        type="button"
                        onClick={() => setShowPassword((v) => !v)}
                        className="absolute right-3 top-1/2 -translate-y-1/2 text-muted-foreground hover:text-gold transition-colors"
                        aria-label={showPassword ? "Hide password" : "Show password"}
                      >
                        {showPassword ? <EyeOff size={18} /> : <Eye size={18} />}
                      </button>
                    </div>
                  </div>
                ))}
                <button
                  type="submit"
                  disabled={loading}
                  className="w-full py-4 bg-primary text-primary-foreground text-[10px] tracking-[0.25em] uppercase hover:bg-gold hover:text-primary transition-colors disabled:opacity-50 btn-glow"
                >
                  {loading ? "Please wait..." : "Update Password"}
                </button>
              </form>
            )}
          </div>
        </div>
      </section>
      <Footer />
    </div>
  );
}
