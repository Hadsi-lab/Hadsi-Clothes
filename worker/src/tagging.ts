// Tagging one clothing item from photos, with OpenAI (default) or Claude.

import Anthropic from "@anthropic-ai/sdk";
import { type Env } from "./env";
import { UpstreamError } from "./errors";
import { TAGGING_INSTRUCTIONS, TAGS_SCHEMA } from "./schema";
import type { ImageType } from "./photos";

export interface Photo {
  data: string; // base64
  type: ImageType;
}

export interface Tagger {
  name: string;
  model: string;
  tag(photos: Photo[], signal: AbortSignal): Promise<Record<string, unknown>>;
}

export function makeTagger(env: Env): Tagger {
  return (env.AI_PROVIDER ?? "openai") === "anthropic" ? anthropicTagger(env) : openaiTagger(env);
}

const ask = (n: number) => `${n} photo(s) of one item. Tag it.`;

function parse(text: string | undefined, who: string): Record<string, unknown> {
  if (!text) throw new UpstreamError(`${who} returned no tags.`);
  try {
    return JSON.parse(text) as Record<string, unknown>;
  } catch {
    throw new UpstreamError(`${who} returned malformed tags.`);
  }
}

function openaiTagger(env: Env): Tagger {
  const model = env.OPENAI_MODEL ?? "gpt-5.4-mini";
  return {
    name: "openai",
    model,
    async tag(photos, signal) {
      const res = await fetch(`${env.OPENAI_BASE_URL ?? "https://api.openai.com/v1"}/responses`, {
        method: "POST",
        signal,
        headers: { Authorization: `Bearer ${env.OPENAI_API_KEY ?? ""}`, "Content-Type": "application/json" },
        body: JSON.stringify({
          model,
          instructions: TAGGING_INSTRUCTIONS,
          input: [{
            role: "user",
            content: [
              ...photos.map((p) => ({ type: "input_image", image_url: `data:${p.type};base64,${p.data}`, detail: "high" })),
              { type: "input_text", text: ask(photos.length) },
            ],
          }],
          text: { format: { type: "json_schema", name: "item_tags", schema: TAGS_SCHEMA, strict: true } },
          max_output_tokens: 4000,
        }),
      });
      if (!res.ok) throw new UpstreamError(`OpenAI tagging failed (${res.status}): ${(await res.text()).slice(0, 300)}`);
      const out = (await res.json()) as { output?: { type: string; content?: { type: string; text?: string }[] }[] };
      const parts = (out.output ?? []).filter((o) => o.type === "message").flatMap((o) => o.content ?? []);
      if (parts.some((c) => c.type === "refusal")) throw new UpstreamError("OpenAI declined to tag these photos.");
      return parse(parts.find((c) => c.type === "output_text")?.text, "OpenAI");
    },
  };
}

function anthropicTagger(env: Env): Tagger {
  const model = env.ANTHROPIC_MODEL ?? "claude-opus-5-5";
  const effort = (env.ANTHROPIC_EFFORT ?? "low") as "low" | "medium" | "high";
  return {
    name: "anthropic",
    model,
    async tag(photos, signal) {
      const client = new Anthropic({ apiKey: env.ANTHROPIC_API_KEY, maxRetries: 1 });
      let response;
      try {
        response = await client.beta.messages.create(
          {
            model,
            max_tokens: 16000,
            system: TAGGING_INSTRUCTIONS,
            messages: [{
              role: "user",
              content: [
                ...photos.map((p) => ({
                  type: "image" as const,
                  source: { type: "base64" as const, media_type: p.type, data: p.data },
                })),
                { type: "text" as const, text: ask(photos.length) },
              ],
            }],
            output_config: { effort, format: { type: "json_schema", schema: TAGS_SCHEMA as unknown as Record<string, unknown> } },
            // If the model declines on policy grounds, the API retries on its default fallback.
            betas: ["server-side-fallback-2026-07-01"],
            fallbacks: "default",
          },
          { signal },
        );
      } catch (e) {
        if (e instanceof Anthropic.RateLimitError) throw new UpstreamError("Claude is rate limited.");
        if (e instanceof Anthropic.APIError) throw new UpstreamError(`Claude request failed (${e.status}).`);
        throw e;
      }
      if (response.stop_reason === "refusal") throw new UpstreamError("Claude declined to tag these photos.");
      if (response.stop_reason === "max_tokens") throw new UpstreamError("Claude's answer was cut off.");
      const text = response.content.find((b) => b.type === "text");
      return parse(text?.type === "text" ? text.text : undefined, "Claude");
    },
  };
}
