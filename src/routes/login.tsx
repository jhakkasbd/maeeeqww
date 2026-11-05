import { createFileRoute, useNavigate } from "@tanstack/react-router";
import { useState, useEffect } from "react";
import { useAuth } from "@/hooks/use-auth";
import { Navbar } from "@/components/Navbar";
import { Footer } from "@/components/Footer";
import { Eye, EyeOff } from "lucide-react";

export const Route = createFileRoute("/login")({
  head: () => ({
    meta: [
      { title: "Login — Jhakkas" },
      { name: "description", content: "Sign in to your Jhakkas account." },
    ],
  }),
  component: LoginPage,
});

function LoginPage() {
  const { user, signIn, signUp, resetPassword } = useAuth();
  const navigate = useNavigate();
  const [isSignUp, setIsSignUp] = useState(false);
  const [isForgotPassword, setIsForgotPassword] = useState(false);
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [fullName, setFullName] = useState("");
  const [error, setError] = useState("");
  const [info, setInfo] = useState("");
  const [loading, setLoading] = useState(false);
  const [showPassword, setShowPassword] = useState(false);

  useEffect(() => {
    if (user) {
      navigate({ to: "/account" });
    }
  }, [user, navigate]);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError("");
    setInfo("");
    setLoading(true);
    try {
      if (isForgotPassword) {
        await resetPassword(email);
        setInfo("Password reset link sent to your email.");
      } else if (isSignUp) {
        await signUp(email, password, fullName);
        await signIn(email, password);
        navigate({ to: "/account" });
      } else {
        await signIn(email, password);
        navigate({ to: "/account" });
      }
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
            <p className="text-[10px] tracking-[0.3em] uppercase text-gold mb-4">
              {isForgotPassword ? "Recover Access" : isSignUp ? "Join the House" : "Welcome Back"}
            </p>
            <h1 className="font-serif text-3xl md:text-4xl text-foreground">
              {isForgotPassword ? "Forgot Password" : isSignUp ? "Create Account" : "Sign In"}
            </h1>
            <div className="sep-line mt-6" />
          </div>

          <div className="bg-card p-8 md:p-10 border border-border shadow-[0_20px_60px_-30px_oklch(0_0_0/0.15)]">
            {error && (
              <div className="mb-5 p-3 bg-destructive/10 text-destructive text-sm text-center">
                {error}
              </div>
            )}
            {info && (
              <div className="mb-5 p-3 bg-gold/10 text-foreground text-sm text-center border border-gold/30">
                {info}
              </div>
            )}

            <form onSubmit={handleSubmit} className="space-y-4">
              {isSignUp && !isForgotPassword && (
                <div>
                  <label className="text-[10px] tracking-[0.25em] uppercase text-muted-foreground mb-2 block">
                    Full Name
                  </label>
                  <input
                    type="text"
                    value={fullName}
                    onChange={(e) => setFullName(e.target.value)}
                    autoCapitalize="none"
                    autoCorrect="off"
                    spellCheck={false}
                    className="w-full px-4 py-3.5 bg-transparent border border-border text-sm focus:outline-none focus:border-gold transition-colors"
                    placeholder="Your full name"
                    required
                  />
                </div>
              )}
              <div>
                <label className="text-[10px] tracking-[0.25em] uppercase text-muted-foreground mb-2 block">
                  Email
                </label>
                <input
                  type="email"
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  autoCapitalize="none"
                  autoCorrect="off"
                  spellCheck={false}
                  className="w-full px-4 py-3.5 bg-transparent border border-border text-sm focus:outline-none focus:border-gold transition-colors"
                  placeholder="your@email.com"
                  required
                />
              </div>
              {!isForgotPassword && (
                <div>
                  <label className="text-[10px] tracking-[0.25em] uppercase text-muted-foreground mb-2 block">
                    Password
                  </label>
                  <div className="relative">
                    <input
                      type={showPassword ? "text" : "password"}
                      value={password}
                      onChange={(e) => setPassword(e.target.value)}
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
              )}
              <button
                type="submit"
                disabled={loading}
                className="w-full py-4 bg-primary text-primary-foreground text-[10px] tracking-[0.25em] uppercase hover:bg-gold hover:text-primary transition-colors disabled:opacity-50 btn-glow"
              >
                {loading
                  ? "Please wait..."
                  : isForgotPassword
                    ? "Send Reset Link"
                    : isSignUp
                      ? "Create Account"
                      : "Sign In"}
              </button>
            </form>

            {!isSignUp && !isForgotPassword && (
              <button
                type="button"
                onClick={() => {
                  setIsForgotPassword(true);
                  setError("");
                  setInfo("");
                }}
                className="mt-5 w-full text-center text-sm text-gold hover:underline"
              >
                Forgot password?
              </button>
            )}

            <p className="text-center text-sm text-muted-foreground mt-6">
              {isForgotPassword
                ? "Remember your password?"
                : isSignUp
                  ? "Already have an account?"
                  : "Don't have an account?"}{" "}
              <button
                onClick={() => {
                  setIsForgotPassword(false);
                  setIsSignUp(isForgotPassword ? false : !isSignUp);
                  setError("");
                  setInfo("");
                }}
                className="text-gold hover:underline"
              >
                {isForgotPassword ? "Sign In" : isSignUp ? "Sign In" : "Create one"}
              </button>
            </p>
          </div>
        </div>
      </section>

      <Footer />
    </div>
  );
}
