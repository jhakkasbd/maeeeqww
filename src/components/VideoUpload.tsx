import { useRef, useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { Upload, X, Film, Loader2, Video as VideoIcon } from "lucide-react";

interface VideoUploadProps {
  value: string;
  onChange: (url: string) => void;
  label?: string;
  folder?: string;
  /** Max size in MB. Default 50MB. */
  maxSizeMB?: number;
}

export function VideoUpload({
  value,
  onChange,
  label = "Video",
  folder = "videos",
  maxSizeMB = 50,
}: VideoUploadProps) {
  const [uploading, setUploading] = useState(false);
  const [progress, setProgress] = useState(0);
  const [error, setError] = useState("");
  const inputRef = useRef<HTMLInputElement>(null);

  const handleFileSelect = async (file: File) => {
    setError("");
    setProgress(0);

    if (file.size > maxSizeMB * 1024 * 1024) {
      setError(`File too large (max ${maxSizeMB}MB).`);
      return;
    }
    if (!file.type.startsWith("video/")) {
      setError("Only video files allowed.");
      return;
    }

    setUploading(true);
    const ext = file.name.split(".").pop() || "mp4";
    const path = `${folder}/${Date.now()}-${Math.random().toString(36).slice(2, 8)}.${ext}`;

    const { error: uploadError } = await supabase.storage
      .from("product-images")
      .upload(path, file, { cacheControl: "3600", upsert: false, contentType: file.type });

    if (uploadError) {
      setError(uploadError.message);
      setUploading(false);
      return;
    }

    const { data } = supabase.storage.from("product-images").getPublicUrl(path);
    onChange(data.publicUrl);
    setProgress(100);
    setUploading(false);
    if (inputRef.current) inputRef.current.value = "";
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
        accept="video/*"
        onChange={handleChange}
        className="hidden"
      />

      {value ? (
        <div className="relative inline-block group">
          <video
            src={value}
            className="w-64 h-40 object-cover border border-border bg-secondary"
            muted
            playsInline
            preload="metadata"
          />
          <button
            type="button"
            onClick={() => onChange("")}
            className="absolute -top-2 -right-2 w-7 h-7 rounded-full bg-destructive text-destructive-foreground flex items-center justify-center shadow-lg hover:scale-110 transition-transform"
            aria-label="Remove video"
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
          className="w-64 h-40 border-2 border-dashed border-border hover:border-gold flex flex-col items-center justify-center gap-2 text-muted-foreground hover:text-gold transition-colors text-xs"
        >
          {uploading ? (
            <>
              <Loader2 size={20} className="animate-spin" />
              <span>Uploading{progress ? ` ${progress}%` : "..."}</span>
            </>
          ) : (
            <>
              <Film size={22} strokeWidth={1.5} />
              <span className="tracking-wider uppercase">Upload Video</span>
              <span className="text-[10px] text-muted-foreground/70">
                Max {maxSizeMB}MB · MP4 / WebM
              </span>
            </>
          )}
        </button>
      )}

      {/* URL input fallback */}
      <div className="mt-2 flex items-center gap-2">
        <VideoIcon size={12} className="text-muted-foreground/50 flex-shrink-0" />
        <input
          type="text"
          value={value}
          onChange={(e) => onChange(e.target.value)}
          placeholder="...or paste video URL (.mp4, .webm)"
          className="flex-1 px-2 py-1.5 border border-border text-xs focus:outline-none focus:border-gold bg-background"
        />
      </div>

      {error && <p className="text-xs text-destructive mt-2">{error}</p>}
    </div>
  );
}
