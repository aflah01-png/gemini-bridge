// Gemini bridge for Claude: a minimal remote MCP server on Cloudflare Workers.
//
// Secrets (set in Cloudflare dashboard > Worker > Settings > Variables and Secrets):
//   GEMINI_API_KEY  - your Gemini API key from Google AI Studio
//   ACCESS_TOKEN    - a long random string you make up (letters and digits only, 32+ chars)
//
// Optional plain-text variables:
//   TEXT_MODEL      - default "gemini-flash-latest"
//   IMAGE_MODEL     - default "gemini-3.1-flash-image"
//
// Connector URL to give Claude:  https://<your-worker>.workers.dev/mcp/<ACCESS_TOKEN>

const API = "https://generativelanguage.googleapis.com/v1beta";
const SERVER_INFO = { name: "gemini-bridge", version: "1.0.0" };

const TOOLS = [
  {
    name: "ask_gemini",
    description:
      "Send a prompt to Google Gemini and return its text answer. Use for a second opinion from a different model, e.g. critiquing a draft.",
    inputSchema: {
      type: "object",
      properties: {
        prompt: { type: "string", description: "The full prompt, including any draft text to review." },
        system: { type: "string", description: "Optional system instruction for Gemini." },
        model: { type: "string", description: "Optional model ID override, e.g. gemini-3.6-flash." },
      },
      required: ["prompt"],
    },
  },
  {
    name: "generate_image",
    description:
      "Generate an image with Gemini (Nano Banana). Paid per image on the Gemini API; returns the image.",
    inputSchema: {
      type: "object",
      properties: {
        prompt: { type: "string", description: "Description of the image to generate." },
        aspect_ratio: {
          type: "string",
          description: "Optional aspect ratio such as 1:1, 16:9, 9:16, 4:3, 3:4.",
        },
        model: { type: "string", description: "Optional image model ID override." },
      },
      required: ["prompt"],
    },
  },
  {
    name: "analyze_youtube_video",
    description:
      "Have Gemini watch a public YouTube video and answer a question about it (summary, timestamps, details).",
    inputSchema: {
      type: "object",
      properties: {
        youtube_url: { type: "string", description: "Public YouTube URL." },
        question: { type: "string", description: "What to find out from the video." },
        model: { type: "string", description: "Optional model ID override." },
      },
      required: ["youtube_url", "question"],
    },
  },
  {
    name: "list_gemini_models",
    description: "List Gemini model IDs available to this API key.",
    inputSchema: { type: "object", properties: {} },
  },
];

export default {
  async fetch(request, rawEnv) {
    // Trim secrets: values piped in by scripts can carry a trailing newline.
    const env = {
      ACCESS_TOKEN: (rawEnv.ACCESS_TOKEN || "").trim(),
      GEMINI_API_KEY: (rawEnv.GEMINI_API_KEY || "").trim(),
      TEXT_MODEL: (rawEnv.TEXT_MODEL || "").trim(),
      IMAGE_MODEL: (rawEnv.IMAGE_MODEL || "").trim(),
    };
    const url = new URL(request.url);
    const parts = url.pathname.split("/").filter(Boolean); // ["mcp", "<token>"]

    if (!env.ACCESS_TOKEN || !env.GEMINI_API_KEY) {
      return new Response("Server not configured: set GEMINI_API_KEY and ACCESS_TOKEN secrets.", { status: 500 });
    }
    if (parts[0] !== "mcp" || parts.length !== 2 || !safeEqual(parts[1], env.ACCESS_TOKEN)) {
      return new Response("Not found", { status: 404 });
    }
    if (request.method !== "POST") {
      return new Response("Method not allowed", { status: 405, headers: { Allow: "POST" } });
    }

    let body;
    try {
      body = await request.json();
    } catch {
      return json(rpcError(null, -32700, "Parse error"));
    }

    if (Array.isArray(body)) {
      const out = (await Promise.all(body.map((m) => handle(m, env)))).filter(Boolean);
      return out.length ? json(out) : new Response(null, { status: 202 });
    }
    const res = await handle(body, env);
    return res ? json(res) : new Response(null, { status: 202 });
  },
};

async function handle(msg, env) {
  if (!msg || typeof msg !== "object") return rpcError(null, -32600, "Invalid request");
  const { id, method, params } = msg;
  const isNotification = id === undefined || id === null;

  switch (method) {
    case "initialize":
      return rpcResult(id, {
        protocolVersion: params?.protocolVersion || "2025-06-18",
        capabilities: { tools: {} },
        serverInfo: SERVER_INFO,
      });
    case "ping":
      return rpcResult(id, {});
    case "tools/list":
      return rpcResult(id, { tools: TOOLS });
    case "tools/call":
      return rpcResult(id, await callTool(params?.name, params?.arguments || {}, env));
    default:
      if (isNotification) return null; // e.g. notifications/initialized
      return rpcError(id, -32601, `Method not found: ${method}`);
  }
}

async function callTool(name, args, env) {
  try {
    switch (name) {
      case "ask_gemini":
        return await askGemini(args, env);
      case "generate_image":
        return await generateImage(args, env);
      case "analyze_youtube_video":
        return await analyzeVideo(args, env);
      case "list_gemini_models":
        return await listModels(env);
      default:
        return toolError(`Unknown tool: ${name}`);
    }
  } catch (e) {
    return toolError(String(e?.message || e));
  }
}

async function askGemini({ prompt, system, model }, env) {
  if (!prompt) return toolError("prompt is required");
  const body = { contents: [{ role: "user", parts: [{ text: prompt }] }] };
  if (system) body.systemInstruction = { parts: [{ text: system }] };
  const data = await gemini(model || env.TEXT_MODEL || "gemini-flash-latest", body, env);
  return { content: [{ type: "text", text: extractText(data) || "(Gemini returned no text)" }] };
}

async function generateImage({ prompt, aspect_ratio, model }, env) {
  if (!prompt) return toolError("prompt is required");
  const body = {
    contents: [{ role: "user", parts: [{ text: prompt }] }],
    generationConfig: { responseModalities: ["TEXT", "IMAGE"] },
  };
  if (aspect_ratio) body.generationConfig.imageConfig = { aspectRatio: aspect_ratio };
  const data = await gemini(model || env.IMAGE_MODEL || "gemini-3.1-flash-image", body, env);

  const content = [];
  for (const p of data?.candidates?.[0]?.content?.parts || []) {
    const inline = p.inlineData || p.inline_data;
    if (inline?.data) {
      content.push({ type: "image", data: inline.data, mimeType: inline.mimeType || inline.mime_type || "image/png" });
    } else if (p.text) {
      content.push({ type: "text", text: p.text });
    }
  }
  if (!content.some((c) => c.type === "image")) {
    const reason = data?.candidates?.[0]?.finishReason || data?.promptFeedback?.blockReason || "unknown";
    return toolError(`No image returned (reason: ${reason}). ${extractText(data) || ""}`.trim());
  }
  return { content };
}

async function analyzeVideo({ youtube_url, question, model }, env) {
  if (!youtube_url || !question) return toolError("youtube_url and question are required");
  if (!/^https:\/\/(www\.|m\.)?(youtube\.com|youtu\.be)\//.test(youtube_url)) {
    return toolError("Only public YouTube URLs are supported.");
  }
  const body = {
    contents: [{ role: "user", parts: [{ fileData: { fileUri: youtube_url } }, { text: question }] }],
  };
  const data = await gemini(model || env.TEXT_MODEL || "gemini-flash-latest", body, env);
  return { content: [{ type: "text", text: extractText(data) || "(Gemini returned no text)" }] };
}

async function listModels(env) {
  const r = await fetch(`${API}/models?pageSize=200`, { headers: { "x-goog-api-key": env.GEMINI_API_KEY } });
  const data = await r.json();
  if (!r.ok) return toolError(apiErr(r.status, data));
  const names = (data.models || [])
    .filter((m) => (m.supportedGenerationMethods || []).includes("generateContent"))
    .map((m) => m.name.replace(/^models\//, ""));
  return { content: [{ type: "text", text: names.join("\n") || "(no models)" }] };
}

async function gemini(model, body, env) {
  const id = String(model).replace(/^models\//, "");
  if (!/^[a-zA-Z0-9.\-_]+$/.test(id)) throw new Error(`Invalid model ID: ${id}`);
  const r = await fetch(`${API}/models/${id}:generateContent`, {
    method: "POST",
    headers: { "content-type": "application/json", "x-goog-api-key": env.GEMINI_API_KEY },
    body: JSON.stringify(body),
  });
  const data = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(apiErr(r.status, data));
  return data;
}

function extractText(data) {
  return (data?.candidates?.[0]?.content?.parts || [])
    .filter((p) => p.text && !p.thought)
    .map((p) => p.text)
    .join("\n")
    .trim();
}

function apiErr(status, data) {
  return `Gemini API error ${status}: ${data?.error?.message || "no details"}`;
}

function toolError(text) {
  return { content: [{ type: "text", text }], isError: true };
}

function rpcResult(id, result) {
  return { jsonrpc: "2.0", id, result };
}

function rpcError(id, code, message) {
  return { jsonrpc: "2.0", id, error: { code, message } };
}

function json(obj) {
  return new Response(JSON.stringify(obj), { headers: { "content-type": "application/json" } });
}

// Constant-time string compare so the token can't be guessed by timing.
function safeEqual(a, b) {
  if (typeof a !== "string" || typeof b !== "string") return false;
  let diff = a.length ^ b.length;
  for (let i = 0; i < Math.max(a.length, b.length); i++) {
    diff |= (a.charCodeAt(i) || 0) ^ (b.charCodeAt(i) || 0);
  }
  return diff === 0;
}
