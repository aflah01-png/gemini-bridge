# gemini-bridge

A small remote MCP server on Cloudflare Workers that lets Claude use Google Gemini.

## Tools
- `ask_gemini`: text prompt, e.g. a second opinion on a draft
- `generate_image`: image generation (Nano Banana), paid per image
- `analyze_youtube_video`: Gemini watches a public YouTube video and answers a question
- `list_gemini_models`: models available to the API key

## Secrets (never commit these)
| Name | What |
|---|---|
| `GEMINI_API_KEY` | Gemini API key from Google AI Studio |
| `ACCESS_TOKEN` | Long random string, letters and digits only, 32+ chars |

Set them in the Cloudflare dashboard (Worker > Settings > Variables and Secrets).

## Optional variables
`TEXT_MODEL` (default `gemini-flash-latest`) and `IMAGE_MODEL` (default `gemini-3.1-flash-image`), set in `wrangler.toml`.

## Connector URL
`https://<worker>.workers.dev/mcp/<ACCESS_TOKEN>`

Add it in claude.ai: Settings > Connectors > Add custom connector. Treat this URL like a password.

## Deploy
Either paste `src/index.js` into the Cloudflare dashboard editor, or:
```
npx wrangler deploy
```

## Safety
- Workers Free plan: over the daily limit, requests fail (Error 1027); nothing is billed.
- Gemini billing is prepaid with auto-reload off.
- Requests without the correct token get 404.

## Disclaimer
Unofficial project. Not affiliated with Google or Anthropic. You bring your own Gemini API key and Cloudflare account and are responsible for their costs.

## License
MIT

## New here?
Follow the step-by-step [setup guide](SETUP.md).
