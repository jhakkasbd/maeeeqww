import { useRef, useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { Upload, X, Loader2, Star, Link as LinkIcon, Plus } from "lucide-react";

interface MultiImageUploadProps {
  value: string[];
  onChange: (urls: string[]) => void;
  max?: number;
  folder?: string;
  label?: string;
}

export function MultiImageUpload({
  value,
  onChange,
  max = 6,
  folder = "products",
  label = "Product Images",
}: MultiImageUploadProps) {
  const [uploading, setUploading] = useState(false);
  const [error, setError] = useState("");
  const [urlInput, setUrlInput] = useState("");
  const inputRef = useRef<HTMLInputElement>(null);

  const slotsLeft = Math.max(0, max - value.length);

  const handleFiles = async (files: FileList) => {
    setError("");
    const arr = Array.from(files).slice(0, slotsLeft);
    if (arr.length === 0) return;

    setUploading(true);
    const uploaded: string[] = [];

    for (const file of arr) {
      if (file.size > 5 * 1024 * 1024) {
        setError(`${file.name} is too large (max 5MB).`);
        continue;
      }
      if (!file.type.startsWith("image/")) {
        setError(`${file.name} is not an image.`);
        continue;
      }

      const ext = file.name.split(".").pop() || "jpg";
      const path = `${folder}/${Date.now()}-${Math.random().toString(36).slice(2, 8)}.${ext}`;

      const { error: uploadError } = await supabase.storage
        .from("product-images")
        .upload(path, file, { cacheControl: "3600", upsert: false });

      if (uploadError) {
        setError(uploadError.message);
        continue;
      }

      const { data } = supabase.storage.from("product-images").getPublicUrl(path);
      uploaded.push(data.publicUrl);
    }

    if (uploaded.length > 0) {
      onChange([...value, ...uploaded].slice(0, max));
    }
    setUploading(false);
    if (inputRef.current) inputRef.current.value = "";
  };

  const addUrl = () => {
    setError("");
    const url = urlInput.trim();
    if (!url) return;
    // Basic URL validation
    try {
      const parsed = new URL(url);
      if (!/^https?:$/.test(parsed.protocol)) throw new Error("Must be http(s)");
    } catch {
      setError("Please enter a valid http(s) image URL.");
      return;
    }
    if (value.length >= max) {
      setError(`Maximum ${max} images allowed.`);
      return;
    }
    if (value.includes(url)) {
      setError("This URL is already added.");
      return;
    }
    onChange([...value, url].slice(0, max));
    setUrlInput("");
  };

  const removeAt = (idx: number) => {
    onChange(value.filter((_, i) => i !== idx));
  };

  const setAsMain = (idx: number) => {
    if (idx === 0) return;
    const next = [...value];
    const [picked] = next.splice(idx, 1);
    next.unshift(picked);
    onChange(next);
  };

  return (
    <div>
      <div className="flex items-center justify-between mb-2">
        <label className="text-[10px] tracking-[0.2em] uppercase text-muted-foreground font-light">
          {label}
        </label>
        <span className="text-[10px] text-muted-foreground">
          {value.length} / {max}
        </span>
      </div>

      <input
        ref={inputRef}
        type="file"
        accept="image/*"
        multiple
        onChange={(e) => e.target.files && handleFiles(e.target.files)}
        className="hidden"
      />

      <div className="grid grid-cols-3 sm:grid-cols-4 md:grid-cols-6 gap-2">
        {value.map((url, idx) => (
          <div
            key={`${url}-${idx}`}
            className="relative group aspect-[3/4] border border-border bg-secondary overflow-hidden"
          >
            <img src={url} alt="" className="w-full h-full object-cover" />
            {idx === 0 && (
              <span className="absolute top-1 left-1 px-1.5 py-0.5 bg-gold text-primary text-[8px] tracking-wider uppercase font-light flex items-center gap-0.5">
                <Star size={8} fill="currentColor" /> Main
              </span>
            )}
            <button
              type="button"
              onClick={() => removeAt(idx)}
              className="absolute -top-1.5 -right-1.5 w-6 h-6 rounded-full bg-destructive text-destructive-foreground flex items-center justify-center shadow-md md:opacity-0 md:group-hover:opacity-100 transition-opacity"
              aria-label="Remove image"
            >
              <X size={12} />
            </button>
            {idx !== 0 && (
              <button
                type="button"
                onClick={() => setAsMain(idx)}
                className="absolute bottom-0 left-0 right-0 py-1 bg-primary/80 text-primary-foreground text-[9px] tracking-wider uppercase md:opacity-0 md:group-hover:opacity-100 transition-opacity"
              >
                Set as Main
              </button>
            )}
          </div>
        ))}

        {slotsLeft > 0 && (
          <button
            type="button"
            onClick={() => inputRef.current?.click()}
            disabled={uploading}
            className="aspect-[3/4] border-2 border-dashed border-border hover:border-gold flex flex-col items-center justify-center gap-1 text-muted-foreground hover:text-gold transition-colors text-[10px]"
          >
            {uploading ? (
              <>
                <Loader2 size={18} className="animate-spin" />
                <span>Uploading...</span>
              </>
            ) : (
              <>
                <Upload size={18} strokeWidth={1.5} />
                <span className="tracking-wider uppercase">Upload</span>
              </>
            )}
          </button>
        )}
      </div>

      {/* URL paste mode — add image by URL */}
      {slotsLeft > 0 && (
        <div className="mt-3 flex gap-2">
          <div className="relative flex-1">
            <LinkIcon
              size={14}
              className="absolute left-3 top-1/2 -translate-y-1/2 text-muted-foreground"
              strokeWidth={1.8}
            />
            <input
              type="url"
              value={urlInput}
              onChange={(e) => setUrlInput(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === "Enter") {
                  e.preventDefault();
                  addUrl();
                }
              }}
              placeholder="Paste image URL (https://...)"
              className="w-full pl-9 pr-3 py-2.5 border border-border text-sm bg-background focus:outline-none focus:border-gold rounded-md"
            />
          </div>
          <button
            type="button"
            onClick={addUrl}
            disabled={!urlInput.trim()}
            className="px-4 py-2.5 bg-primary text-primary-foreground text-[11px] tracking-[0.18em] uppercase rounded-md hover:opacity-90 disabled:opacity-40 disabled:cursor-not-allowed flex items-center gap-1.5"
          >
            <Plus size={14} strokeWidth={2.2} /> Add URL
          </button>
        </div>
      )}

      <p className="text-[10px] text-muted-foreground mt-2 font-light">
        Upload from device <span className="text-foreground/60">or</span> paste image URLs. First
        image is the main/cover. Up to {max} images.
      </p>

      {error && <p className="text-xs text-destructive mt-2">{error}</p>}
    </div>
  );
}
