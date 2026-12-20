// Replaceable AI integration for Farouq. Keys live only in the server settings table.
export interface ChatTurn { role: 'user' | 'assistant'; content: string }
export interface ChatRequest { system: string; messages: ChatTurn[]; maxTokens: number }
export interface ChatResult { text: string; tokensIn: number; tokensOut: number; costMicros: number }
export interface AiProvider { name: string; chat(r: ChatRequest): Promise<ChatResult> }
export interface AiSettings {
  enabled: boolean;
  kind: 'anthropic' | 'openai';   // openai = any OpenAI-compatible endpoint (DeepSeek, etc.)
  baseUrl?: string;
  model: string;
  apiKey?: string;
  priceInPerMTokMicros?: number;  // cost accounting, micro-USD per million tokens
  priceOutPerMTokMicros?: number;
}
export type AiProviderFactory = (s: AiSettings) => AiProvider | null;

function cost(s: AiSettings, tin: number, tout: number) {
  return Math.round((tin * (s.priceInPerMTokMicros ?? 0) + tout * (s.priceOutPerMTokMicros ?? 0)) / 1_000_000);
}

export const defaultAiFactory: AiProviderFactory = (s) => {
  if (!s.enabled || !s.apiKey || !s.model) return null;
  if (s.kind === 'anthropic') {
    return {
      name: 'anthropic',
      async chat(r) {
        const res = await fetch((s.baseUrl || 'https://api.anthropic.com') + '/v1/messages', {
          method: 'POST',
          headers: { 'x-api-key': s.apiKey!, 'anthropic-version': '2023-06-01', 'content-type': 'application/json' },
          body: JSON.stringify({ model: s.model, max_tokens: r.maxTokens, system: r.system, messages: r.messages }),
        });
        if (!res.ok) throw new Error(`ai_http_${res.status}`);
        const j: any = await res.json();
        const text = (j.content ?? []).filter((b: any) => b.type === 'text').map((b: any) => b.text).join('');
        const tin = j.usage?.input_tokens ?? 0, tout = j.usage?.output_tokens ?? 0;
        return { text, tokensIn: tin, tokensOut: tout, costMicros: cost(s, tin, tout) };
      },
    };
  }
  return {
    name: 'openai-compatible',
    async chat(r) {
      const res = await fetch((s.baseUrl || 'https://api.openai.com/v1') + '/chat/completions', {
        method: 'POST',
        headers: { authorization: `Bearer ${s.apiKey}`, 'content-type': 'application/json' },
        body: JSON.stringify({ model: s.model, max_tokens: r.maxTokens, messages: [{ role: 'system', content: r.system }, ...r.messages] }),
      });
      if (!res.ok) throw new Error(`ai_http_${res.status}`);
      const j: any = await res.json();
      const tin = j.usage?.prompt_tokens ?? 0, tout = j.usage?.completion_tokens ?? 0;
      return { text: j.choices?.[0]?.message?.content ?? '', tokensIn: tin, tokensOut: tout, costMicros: cost(s, tin, tout) };
    },
  };
};
