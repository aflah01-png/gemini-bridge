# Setup guide (for beginners)

This guide connects Google Gemini to Claude, so Claude can ask Gemini for a second opinion, generate images and watch YouTube videos for you. No coding needed. It takes about 15 minutes.

## How it works

```
Claude  ->  your Cloudflare Worker  ->  Google Gemini
```

You run a tiny server (a "Worker") on Cloudflare's free plan. Claude talks to it, and it talks to Gemini using your API key. Your key stays on Cloudflare and never appears in your chats.

## What you need

- A Google account (for the Gemini API key)
- A free Cloudflare account
- A Claude account whose plan lets you add custom connectors (Settings > Connectors)
- About 15 minutes

## What it costs

| Part | Cost |
|---|---|
| Cloudflare Worker | Free. On the free plan, if you ever pass the daily limit, requests just fail until midnight UTC. Nothing is billed. |
| Gemini text and YouTube | Free tier available, with rate limits |
| Gemini images | Paid per image. Needs billing turned on |

Prices change. Check the current ones at https://ai.google.dev/pricing before you turn on billing.

**Privacy note:** on Gemini's free tier, Google may use what you send to improve its products. On the paid tier it does not. If you plan to send personal documents (CVs, cover letters, work files), turn on billing.

---

## Quick setup on Windows (about 5 minutes)

A script can do Steps 2 to 5 for you: it deploys the Worker, stores your secrets, tests the connection and copies your connector URL to the clipboard.

1. Get a Gemini API key (Step 1 below).
2. On this repo's GitHub page, click **Code** > **Download ZIP**, then unzip it.
3. Double-click **`setup.bat`** in the unzipped folder and follow the prompts.
   - If Windows shows a security warning, click **More info** > **Run anyway**. You can read exactly what it does in [`scripts/setup.ps1`](scripts/setup.ps1).
   - If you don't have Node.js, the script offers to install it. Then run `setup.bat` again.
   - Your browser opens once so you can approve the Cloudflare sign-in.
4. Do Step 6 (connect it to Claude) and Step 7 (test).

Running the script again later creates a new access token, so you would need to update the connector URL in Claude.

## Quick setup on Mac or Linux (about 5 minutes)

1. Get a Gemini API key (Step 1 below).
2. Download and unzip this repo, then run `bash setup.sh` in Terminal.
   - The script checks for Node.js, signs you in to Cloudflare, deploys the Worker, stores your secrets and tests the connector.
   - Paste your workers.dev address when prompted. Your key and token are not saved to a file.
3. Do Step 6 (connect it to Claude) and Step 7 (test).

If you prefer setting it up by hand, follow the steps below.

---

## Step 1: Get a Gemini API key

1. Go to https://aistudio.google.com and sign in with your Google account.
2. Click **Get API key**, then **Create API key**.
3. Copy the key and keep it somewhere safe, like a password manager.

**Never paste this key into a chat, an email or a public file.**

### Optional: turn on billing (needed for images)

1. In AI Studio, open **Billing** and set it up for the **same project** your key belongs to (you can see the project on the API keys page).
2. If you subscribe to Google AI Pro or Ultra, claim your monthly Google Cloud credits on the billing page. They can pay for API use.
3. Prepaid billing needs a small minimum balance before credits can be used.
4. **Leave auto-reload off.** Then the most you can ever lose is the balance you loaded.

## Step 2: Make an access token

The access token is a long random password that stops strangers from using your Worker. Make one on your own computer.

**Windows (PowerShell):**
```powershell
-join ((48..57)+(65..90)+(97..122) | Get-Random -Count 40 | ForEach-Object {[char]$_})
```

**Mac or Linux (Terminal):**
```bash
openssl rand -hex 20
```

Copy the result and keep it with your API key. Use letters and digits only, because it goes in a web address.

## Step 3: Create the Worker on Cloudflare

1. Go to https://dash.cloudflare.com and sign up (free).
2. Open **Workers & Pages** and click **Create** (or **Create application**).
3. Choose **Start with Hello World**, name it `gemini-bridge` and click **Deploy**.
4. Click **Edit code**.
5. Delete everything in the editor.
6. Open [`src/index.js`](src/index.js) in this repo, click **Raw** and copy all of it.
7. Paste it into the Cloudflare editor and click **Deploy**.

## Step 4: Add your secrets

1. In your Worker, go to **Settings** > **Variables and Secrets** > **Add**.
2. Add two entries, both with type **Secret**:

| Name | Value |
|---|---|
| `GEMINI_API_KEY` | your key from Step 1 |
| `ACCESS_TOKEN` | your token from Step 2 |

3. Save, and deploy again if Cloudflare asks.

The names must match exactly, capitals included.

## Step 5: Build your connector URL

1. On your Worker's overview page, copy its address. It looks like:
   `https://gemini-bridge.your-name.workers.dev`
2. Add `/mcp/` and your access token to the end:
   `https://gemini-bridge.your-name.workers.dev/mcp/YOUR-ACCESS-TOKEN`

**Treat this full URL like a password.** Anyone who has it can spend your Gemini credits.

## Step 6: Connect it to Claude

1. In Claude, go to **Settings** > **Connectors** > **Add custom connector**.
2. Name: `Gemini`
3. URL: your connector URL from Step 5
4. Leave any OAuth fields empty and click **Add**.

## Step 7: Test it

Open a new chat in Claude and try these in order:

1. `List my Gemini models` checks the connection.
2. `Ask Gemini what 17 times 23 is` checks text answers.
3. `Use Gemini to generate an image of a red cube on a white background` checks images (needs billing).
4. `Have Gemini summarise this YouTube video: <link>` checks video.

If test 1 works, everything is connected. Any later failure is about billing or models, not setup.

---

## Troubleshooting

| What you see | What it means | Fix |
|---|---|---|
| `Not found` / 404 | The URL or token is wrong | Check the URL ends in `/mcp/` plus your exact token |
| `Server not configured` | A secret is missing | Re-check both secret names in Step 4 |
| `Gemini API error 400` with "API key not valid" | The key is wrong or was deleted | Create a new key and update `GEMINI_API_KEY` |
| `Gemini API error 402` | Prepaid balance is zero | Add funds or claim credits for the key's project (Step 1) |
| `Gemini API error 429` | Free-tier rate limit reached | Wait, or turn on billing |
| `Gemini API error 404` for a model | That model name no longer exists | Run `List my Gemini models` and set a new name (see below) |
| Cloudflare `Error 1027` | Free plan's daily request limit reached | Wait until midnight UTC |
| Cloudflare `Error 1102` on images | Image too large for the free plan's CPU limit | Use a smaller aspect ratio, or upgrade to Workers Paid |
| "Only public YouTube URLs are supported" | Not a YouTube link, or a private video | Use a public YouTube link |

## Changing the default models

The Worker uses `gemini-flash-latest` for text and `gemini-3.1-flash-image` for images. To change them:

1. Ask Claude to `List my Gemini models` and pick a name.
2. In Cloudflare, go to **Settings** > **Variables and Secrets** and add a plain-text variable (not a secret):
   - `TEXT_MODEL` for text and video
   - `IMAGE_MODEL` for images
3. Save and deploy.

You can also name a model in a single request, for example: `Ask Gemini using gemini-pro-latest to review this draft`.

## Staying safe

- Never put your API key or access token in a chat, a screenshot or a public file.
- Turn on two-step verification for your Cloudflare and Google accounts. Anyone who gets into those can read or change your setup.
- If your connector URL ever leaks, make a new access token, update `ACCESS_TOKEN` in Cloudflare and update the URL in Claude.
- Keep Gemini auto-reload off, so a leak can never charge your card.
- Optional: in Google Cloud Console > APIs & Services > Credentials, restrict your key to the **Generative Language API** only.

## Advanced: deploy from the command line

If you use Git and Node.js, you can deploy from a clone of this repo instead of pasting code:

```bash
npx wrangler login
npx wrangler deploy
npx wrangler secret put GEMINI_API_KEY
npx wrangler secret put ACCESS_TOKEN
```
