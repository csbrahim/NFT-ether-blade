"use client";

export default function GlobalError({ error, reset }: { error: Error & { digest?: string }; reset: () => void }) {
  return (
    <html lang="en">
      <body style={{ background: "#000", color: "#fff", padding: 24, fontFamily: "monospace" }}>
        <h2>Something went wrong</h2>
        <pre style={{ color: "#f87171", whiteSpace: "pre-wrap" }}>{error.message}</pre>
        <button onClick={reset} style={{ marginTop: 16, padding: "8px 16px" }}>Try again</button>
      </body>
    </html>
  );
}