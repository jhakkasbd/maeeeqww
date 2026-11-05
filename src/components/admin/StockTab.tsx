import { useEffect, useState, useCallback } from "react";
import { supabase } from "@/integrations/supabase/client";
import { Save, Search } from "lucide-react";
import type { Tables } from "@/integrations/supabase/types";

type Product = Tables<"products">;

export function StockTab() {
  const [products, setProducts] = useState<Product[]>([]);
  const [loading, setLoading] = useState(true);
  const [search, setSearch] = useState("");
  const [savingId, setSavingId] = useState<string | null>(null);
  const [drafts, setDrafts] = useState<Record<string, Record<string, number>>>({});

  const fetch = useCallback(async () => {
    setLoading(true);
    const { data } = await supabase.from("products").select("*").order("name");
    setProducts(data || []);
    setLoading(false);
  }, []);

  useEffect(() => {
    fetch();
  }, [fetch]);

  const filtered = products.filter((p) => p.name.toLowerCase().includes(search.toLowerCase()));

  const getDraft = (p: Product): Record<string, number> => {
    if (drafts[p.id]) return drafts[p.id];
    const variant = (p.variant_stock as Record<string, number>) || {};
    const size = (p.size_stock as Record<string, number>) || {};
    return Object.keys(variant).length > 0 ? variant : size;
  };

  const updateDraft = (p: Product, key: string, value: number) => {
    const current = getDraft(p);
    setDrafts({ ...drafts, [p.id]: { ...current, [key]: Math.max(0, value) } });
  };

  const save = async (p: Product) => {
    const draft = getDraft(p);
    setSavingId(p.id);
    const variant = (p.variant_stock as Record<string, number>) || {};
    const useVariant = Object.keys(variant).length > 0;
    const totalLeft = Object.values(draft).reduce((s, n) => s + n, 0);
    await supabase
      .from("products")
      .update({
        ...(useVariant ? { variant_stock: draft } : { size_stock: draft }),
        in_stock: totalLeft > 0,
      })
      .eq("id", p.id);
    setSavingId(null);
    const next = { ...drafts };
    delete next[p.id];
    setDrafts(next);
    fetch();
  };

  return (
    <div>
      <div className="mb-8">
        <h1 className="font-serif text-2xl md:text-3xl text-foreground">Stock Management</h1>
        <p className="text-sm text-muted-foreground mt-2">
          Manage inventory per color × size. Stock levels are hidden from customers.
        </p>
      </div>

      <div className="relative mb-6 max-w-md">
        <Search
          size={14}
          className="absolute left-3 top-1/2 -translate-y-1/2 text-muted-foreground"
        />
        <input
          value={search}
          onChange={(e) => setSearch(e.target.value)}
          placeholder="Search products..."
          className="w-full pl-9 pr-3 py-2.5 border border-border text-sm bg-background focus:outline-none focus:border-gold"
        />
      </div>

      {loading ? (
        <div className="flex justify-center py-20">
          <div className="w-6 h-6 border-2 border-gold border-t-transparent rounded-full animate-spin" />
        </div>
      ) : filtered.length === 0 ? (
        <div className="text-center py-16 text-muted-foreground border border-border bg-card">
          No products found.
        </div>
      ) : (
        <div className="space-y-4">
          {filtered.map((p) => {
            const draft = getDraft(p);
            const dirty = !!drafts[p.id];
            const total = Object.values(draft).reduce((s, n) => s + (Number(n) || 0), 0);
            const keys = Object.keys(draft);
            return (
              <div key={p.id} className="bg-card border border-border p-5">
                <div className="flex items-center gap-4 mb-4">
                  {p.image_url && (
                    <img src={p.image_url} alt="" className="w-12 h-14 object-cover bg-secondary" />
                  )}
                  <div className="flex-1">
                    <p className="font-medium">{p.name}</p>
                    <p className="text-xs text-muted-foreground">
                      Total stock: <span className="font-medium text-foreground">{total}</span>
                      {total === 0 && <span className="ml-2 text-destructive">· OUT</span>}
                      {total > 0 && total <= 5 && (
                        <span className="ml-2 text-yellow-600">· LOW</span>
                      )}
                    </p>
                  </div>
                  {dirty && (
                    <button
                      onClick={() => save(p)}
                      disabled={savingId === p.id}
                      className="flex items-center gap-2 px-4 py-2 bg-gold text-primary text-xs letter-wide hover:bg-gold-light disabled:opacity-50"
                    >
                      <Save size={12} /> {savingId === p.id ? "Saving..." : "Save"}
                    </button>
                  )}
                </div>
                {keys.length === 0 ? (
                  <p className="text-xs text-muted-foreground italic">
                    No size/color variants configured. Edit the product first.
                  </p>
                ) : (
                  <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-6 gap-2">
                    {keys.map((k) => (
                      <div key={k} className="border border-border p-2">
                        <p className="text-[10px] tracking-widest uppercase text-muted-foreground mb-1 truncate">
                          {k}
                        </p>
                        <input
                          type="number"
                          min={0}
                          value={draft[k] ?? 0}
                          onChange={(e) => updateDraft(p, k, parseInt(e.target.value) || 0)}
                          className="w-full px-2 py-1.5 border border-border text-sm focus:outline-none focus:border-gold"
                        />
                      </div>
                    ))}
                  </div>
                )}
              </div>
            );
          })}
        </div>
      )}
    </div>
  );
}
