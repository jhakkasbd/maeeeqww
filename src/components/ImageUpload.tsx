import { useState, useRef } from "react";
import { supabase } from "@/integrations/supabase/client";
import { Upload, X, Image as ImageIcon, Loader2 } from "lucide-react";

interface ImageUploadProps {
  value: string;
  onChange: (url: string) => void;
  label?: string;
  folder?: string;
  bucket?: string;
}

export function ImageUpload({
  value,
  onChange,
  label = "Image",
  folder = "general",
  bucket = "product-images",
}: ImageUploadProps) {
  const [uploading, setUploading] = useState(false);
  const [error, setError] = useState("");
  const inputRef = useRef<HTMLInputElement>(null);

  const handleFileSelect = async (file: File) => {
    setError("");
    if (file.size > 5 * 1024 * 1024) {
      setError("File too large (max 5MB).");
      return;
    }
    if (!file.type.startsWith("image/")) {
      setError("Only image files allowed.");
      return;
    }

    setUploading(true);
    const ext = file.name.split(".").pop() || "jpg";
    const path = `${folder}/${Date.now()}-${Math.random().toString(36).slice(2, 8)}.${ext}`;

    const { error: uploadError } = await supabase.storage
      .from(bucket)
      .upload(path, file, { cacheControl: "3600", upsert: false });

    if (uploadError) {
      setError(uploadError.message);
      setUploading(false);
      return;
    }

    const { data } = supabase.storage.from(bucket).getPublicUrl(path);
    onChange(data.publicUrl);
    setUploading(false);
  };

  const handleChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (file) handleFileSelect(file);
  };

  return (
    <div>
      <label className="text-[10px] tracking-[0.2em] uppercase text-muted-foreground font-light mb-2 block">
        {label}
      </label>

      <input
        ref={inputRef}
        type="file"
        accept="image/*"
        onChange={handleChange}
        className="hidden"
      />

      {value ? (
        <div className="relative inline-block group">
          <img src={value} alt="" className="w-32 h-40 object-cover border border-border" />
          <button
            type="button"
            onClick={() => onChange("")}
            className="absolute -top-2 -right-2 w-7 h-7 rounded-full bg-destructive text-destructive-foreground flex items-center justify-center shadow-lg hover:scale-110 transition-transform"
            aria-label="Remove image"
          >
            <X size={14} />
          </button>
          <button
            type="button"
            onClick={() => inputRef.current?.click()}
            disabled={uploading}
            className="absolute inset-0 bg-primary/70 text-primary-foreground opacity-0 group-hover:opacity-100 flex items-center justify-center text-xs tracking-wider uppercase transition-opacity"
          >
            {uploading ? <Loader2 size={16} className="animate-spin" /> : "Replace"}
          </button>
        </div>
      ) : (
        <button
          type="button"
          onClick={() => inputRef.current?.click()}
          disabled={uploading}
          className="w-32 h-40 border-2 border-dashed border-border hover:border-gold flex flex-col items-center justify-center gap-2 text-muted-foreground hover:text-gold transition-colors text-xs"
        >
          {uploading ? (
            <>
              <Loader2 size={20} className="animate-spin" />
              <span>Uploading...</span>
            </>
          ) : (
            <>
              <Upload size={20} strokeWidth={1.5} />
              <span className="tracking-wider uppercase">Upload</span>
            </>
          )}
        </button>
      )}

      {/* URL input fallback */}
      <div className="mt-2 flex items-center gap-2">
        <ImageIcon size={12} className="text-muted-foreground/50 flex-shrink-0" />
        <input
          type="text"
          value={value}
          onChange={(e) => onChange(e.target.value)}
          placeholder="...or paste image URL"
          className="flex-1 px-2 py-1.5 border border-border text-xs focus:outline-none focus:border-gold bg-background"
        />
      </div>

      {error && <p className="text-xs text-destructive mt-2">{error}</p>}
    </div>
  );
}
