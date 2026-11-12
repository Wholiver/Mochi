import type { Tool } from "../registry.js";

export const datetimeTools: Tool[] = [
  {
    name: "datetime_now",
    source: "agent",
    description: "返回当前本地时间与时区信息。",
    parameters: {
      type: "object",
      properties: {
        locale: { type: "string" },
      },
    },
    async execute(args) {
      const now = new Date();
      const locale = String(args.locale ?? "zh-CN");
      return JSON.stringify(
        {
          iso: now.toISOString(),
          local: now.toLocaleString(locale, { hour12: false }),
          timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone,
          epochMs: now.getTime(),
        },
        null,
        2,
      );
    },
  },
];
