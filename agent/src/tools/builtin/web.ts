import type { Tool } from "../registry.js";

export const webTools: Tool[] = [
  {
    name: "web_search",
    source: "agent",
    description: "使用 DuckDuckGo Instant Answer 做轻量网页检索。",
    parameters: {
      type: "object",
      properties: {
        query: { type: "string" },
      },
      required: ["query"],
    },
    async execute(args) {
      const query = String(args.query ?? "").trim();
      if (!query) return "error: empty query";
      const url = `https://api.duckduckgo.com/?q=${encodeURIComponent(query)}&format=json&no_html=1&skip_disambig=1`;
      const res = await fetch(url, { headers: { "User-Agent": "NotchAgent/1.0" } });
      if (!res.ok) return `error: HTTP ${res.status}`;
      const data = (await res.json()) as any;
      const lines: string[] = [];
      if (data.AbstractText) lines.push(`摘要: ${data.AbstractText}`);
      if (data.AbstractURL) lines.push(`来源: ${data.AbstractURL}`);
      const related = Array.isArray(data.RelatedTopics) ? data.RelatedTopics : [];
      for (const item of related.slice(0, 8)) {
        if (item.Text) lines.push(`- ${item.Text}${item.FirstURL ? ` (${item.FirstURL})` : ""}`);
        if (Array.isArray(item.Topics)) {
          for (const t of item.Topics.slice(0, 3)) {
            if (t.Text) lines.push(`- ${t.Text}`);
          }
        }
      }
      return lines.join("\n") || "未找到简明结果，可改用 web_fetch 打开具体 URL。";
    },
  },
  {
    name: "web_fetch",
    source: "agent",
    description: "抓取 URL 文本内容（截断）。",
    parameters: {
      type: "object",
      properties: {
        url: { type: "string" },
        maxChars: { type: "number" },
      },
      required: ["url"],
    },
    async execute(args) {
      const url = String(args.url ?? "");
      if (!/^https?:\/\//i.test(url)) return "error: only http(s) URLs allowed";
      const maxChars = Number(args.maxChars ?? 20_000);
      const res = await fetch(url, {
        headers: { "User-Agent": "NotchAgent/1.0" },
        redirect: "follow",
      });
      const text = await res.text();
      const cleaned = text
        .replace(/<script[\s\S]*?<\/script>/gi, " ")
        .replace(/<style[\s\S]*?<\/style>/gi, " ")
        .replace(/<[^>]+>/g, " ")
        .replace(/\s+/g, " ")
        .trim();
      return `HTTP ${res.status}\n${cleaned.slice(0, maxChars)}`;
    },
  },
  {
    name: "http_request",
    source: "agent",
    description: "发送通用 HTTP 请求（用于公开 API）。",
    parameters: {
      type: "object",
      properties: {
        method: { type: "string", enum: ["GET", "POST", "PUT", "PATCH", "DELETE"] },
        url: { type: "string" },
        headers: { type: "object", additionalProperties: { type: "string" } },
        body: { type: "string" },
        maxChars: { type: "number" },
      },
      required: ["url"],
    },
    async execute(args) {
      const url = String(args.url ?? "");
      if (!/^https?:\/\//i.test(url)) return "error: only http(s) URLs allowed";
      const method = String(args.method ?? "GET").toUpperCase();
      const headers = (args.headers as Record<string, string> | undefined) ?? {};
      const res = await fetch(url, {
        method,
        headers,
        body: args.body != null ? String(args.body) : undefined,
      });
      const text = await res.text();
      const maxChars = Number(args.maxChars ?? 30_000);
      return `HTTP ${res.status}\n${text.slice(0, maxChars)}`;
    },
  },
];
